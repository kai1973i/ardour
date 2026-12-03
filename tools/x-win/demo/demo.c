/* demo.c - the demo application of the Linux -> Windows cross build.
 *
 * It exists to show that the cross stack links into a real Windows program:
 * a plain Win32 window painted with cairo's win32 surface, animated by a glib
 * timer that runs inside the Win32 message pump, with gio writing a run report
 * next to the executable.  GTK is deliberately not involved; the toolkit under
 * libs/tk is a later stage (AGENTS.md M3).
 *
 * Build (cross, produces a PE32+ GUI executable and its DLLs):
 *     tools/x-win/build-demo.sh
 */

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#include <cairo.h>
#include <cairo-win32.h>
#include <glib.h>
#include <gio/gio.h>

#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DEMO_TIMER_MS 33
#define DEMO_SELF_TEST_FRAMES 90

typedef struct {
	HWND hwnd;
	double phase;
	double amplitude;
	unsigned frames;
	unsigned ticks;
	unsigned paints;
	unsigned paint_errors;
	unsigned self_test_frames;   /* 0: interactive */
	cairo_status_t last_status;
	guint tick_id;
	guint dll_count;

	/* double buffer, created lazily per client size */
	HDC memdc;
	HBITMAP membmp;
	HBITMAP old_bmp;
	int buf_w;
	int buf_h;
} Demo;

static Demo demo;

static gchar *demo_dir(void)
{
	wchar_t buf[32768];
	DWORD len;
	gchar *utf8;
	gchar *dir;

	len = GetModuleFileNameW(NULL, buf, (DWORD) G_N_ELEMENTS(buf));
	if (len == 0 || (gsize) len >= G_N_ELEMENTS(buf)) {
		return NULL;
	}

	utf8 = g_utf16_to_utf8((const gunichar2 *) buf, (glong) len,
	                       NULL, NULL, NULL);
	if (!utf8) {
		return NULL;
	}

	dir = g_path_get_dirname(utf8);
	g_free(utf8);
	return dir;
}

#ifdef DEMO_TRACE
/* Diagnostics for a Wine run: every stage goes to demo-trace.log next to the
 * executable. Compiled out unless the build passes -DDEMO_TRACE. */
static void demo_trace(const char *fmt, ...)
{
	va_list ap;
	gchar *msg;
	gchar *path;
	gchar *dir = demo_dir();
	FILE *file;

	if (!dir) {
		return;
	}

	va_start(ap, fmt);
	msg = g_strdup_vprintf(fmt, ap);
	va_end(ap);

	path = g_build_filename(dir, "demo-trace.log", NULL);
	file = fopen(path, "a");
	if (file) {
		fprintf(file, "%s\n", msg);
		fclose(file);
	}

	g_free(path);
	g_free(msg);
	g_free(dir);
}
#else
#define demo_trace(...) do { } while (0)
#endif

static guint demo_count_dlls(const gchar *dir)
{
	GFile *directory;
	GFileEnumerator *entries;
	GFileInfo *info;
	guint count = 0;

	if (!dir) {
		return 0;
	}

	directory = g_file_new_for_path(dir);
	entries = g_file_enumerate_children(directory,
	                                    G_FILE_ATTRIBUTE_STANDARD_NAME,
	                                    G_FILE_QUERY_INFO_NONE, NULL, NULL);
	if (entries) {
		while ((info = g_file_enumerator_next_file(entries, NULL, NULL))) {
			const gchar *name = g_file_info_get_name(info);
			if (name && g_str_has_suffix(name, ".dll")) {
				count++;
			}
			g_object_unref(info);
		}
		g_object_unref(entries);
	}
	g_object_unref(directory);
	return count;
}

static void demo_release_buffer(Demo *d)
{
	if (d->memdc) {
		if (d->old_bmp) {
			SelectObject(d->memdc, d->old_bmp);
			d->old_bmp = NULL;
		}
		DeleteDC(d->memdc);
		d->memdc = NULL;
	}
	if (d->membmp) {
		DeleteObject(d->membmp);
		d->membmp = NULL;
	}
	d->buf_w = 0;
	d->buf_h = 0;
}

static void demo_ensure_buffer(Demo *d, HDC reference, int w, int h)
{
	if (d->memdc && d->buf_w == w && d->buf_h == h) {
		return;
	}

	demo_release_buffer(d);

	d->memdc = CreateCompatibleDC(reference);
	if (!d->memdc) {
		return;
	}
	d->membmp = CreateCompatibleBitmap(reference, w, h);
	if (!d->membmp) {
		DeleteDC(d->memdc);
		d->memdc = NULL;
		return;
	}
	d->old_bmp = (HBITMAP) SelectObject(d->memdc, d->membmp);
	d->buf_w = w;
	d->buf_h = h;
}

static void demo_text(cairo_t *cr, double x, double y, double size,
                      double r, double g, double b, const char *text)
{
	cairo_select_font_face(cr, "Segoe UI", CAIRO_FONT_SLANT_NORMAL,
	                       CAIRO_FONT_WEIGHT_NORMAL);
	cairo_set_font_size(cr, size);
	cairo_set_source_rgb(cr, r, g, b);
	cairo_move_to(cr, x, y);
	cairo_show_text(cr, text);
}

static void demo_paint(Demo *d, HDC target, int w, int h)
{
	HDC surface_dc = target;
	cairo_surface_t *surface;
	cairo_t *cr;
	gchar *versions;
	gchar *stack_line;
	gchar *hint;
	int x;

	demo_trace("paint %u: begin on %dx%d", d->paints + 1, w, h);
	demo_ensure_buffer(d, target, w, h);
	if (d->memdc) {
		surface_dc = d->memdc;
	}
	demo_trace("paint %u: buffer %s", d->paints + 1,
	           d->memdc ? "ready" : "missing, drawing directly");

	surface = cairo_win32_surface_create(surface_dc);
	demo_trace("paint %u: win32 surface %s", d->paints + 1,
	           cairo_status_to_string(cairo_surface_status(surface)));
	cr = cairo_create(surface);
	demo_trace("paint %u: context %s", d->paints + 1,
	           cairo_status_to_string(cairo_status(cr)));
	d->paints++;
	demo_trace("paint %u on %dx%d, surface %s, context %s", d->paints, w, h,
	           cairo_status_to_string(cairo_surface_status(surface)),
	           cairo_status_to_string(cairo_status(cr)));

	cairo_set_source_rgb(cr, 0.07, 0.08, 0.10);
	cairo_paint(cr);

	/* horizontal grid */
	cairo_set_line_width(cr, 1.0);
	cairo_set_source_rgba(cr, 0.45, 0.60, 0.75, 0.16);
	for (x = 1; x < 8; x++) {
		double y = (double) h * (double) x / 8.0 + 0.5;
		cairo_move_to(cr, 0, y);
		cairo_line_to(cr, w, y);
	}
	cairo_stroke(cr);

	/* centre line */
	cairo_set_source_rgba(cr, 0.90, 0.95, 1.00, 0.22);
	cairo_move_to(cr, 0, (double) h * 0.5 + 0.5);
	cairo_line_to(cr, w, (double) h * 0.5 + 0.5);
	cairo_stroke(cr);

	/* the waveform the animation moves */
	cairo_set_line_width(cr, 2.0);
	cairo_set_source_rgb(cr, 0.36, 0.78, 0.96);
	for (x = 0; x < w; x++) {
		double t = (double) x / (double) w;
		double envelope = 0.35 + 0.65 * sin(G_PI * t);
		double y = (double) h * 0.5
		           + sin((t * 5.0 + d->phase) * 2.0 * G_PI)
		                 * (double) h * 0.30 * d->amplitude * envelope;
		if (x == 0) {
			cairo_move_to(cr, x, y);
		} else {
			cairo_line_to(cr, x, y);
		}
	}
	cairo_stroke(cr);

	/* playhead */
	cairo_set_line_width(cr, 1.5);
	cairo_set_source_rgba(cr, 1.00, 0.72, 0.28, 0.85);
	{
		double px = fmod(d->phase * 2.0, 1.0) * (double) w;
		cairo_move_to(cr, px, 0);
		cairo_line_to(cr, px, h);
		cairo_stroke(cr);
	}

	demo_text(cr, 24, 40, 20, 0.92, 0.95, 1.00,
	          "Ardour cross stack - demo application");

	versions = g_strdup_printf("glib %u.%u.%u    cairo %s",
	                           (guint) glib_major_version,
	                           (guint) glib_minor_version,
	                           (guint) glib_micro_version,
	                           cairo_version_string());
	demo_text(cr, 24, 64, 13, 0.60, 0.67, 0.75, versions);

	stack_line = g_strdup_printf(
		"%u DLLs beside the executable, %u frames, amplitude %.2f",
		d->dll_count, d->frames, d->amplitude);
	demo_text(cr, 24, (double) h - 46, 13, 0.60, 0.67, 0.75, stack_line);

	hint = g_strdup("drag with the left button to change the amplitude "
	                "- ESC quits");
	demo_text(cr, 24, (double) h - 26, 13, 0.45, 0.52, 0.60, hint);

	g_free(versions);
	g_free(stack_line);
	g_free(hint);

	d->last_status = cairo_status(cr);
	if (d->last_status != CAIRO_STATUS_SUCCESS) {
		d->paint_errors++;
		g_printerr("demo: cairo error while drawing: %s\n",
		           cairo_status_to_string(d->last_status));
	}

	cairo_surface_flush(surface);
	GdiFlush();
	cairo_destroy(cr);
	cairo_surface_destroy(surface);

	if (d->memdc) {
		BitBlt(target, 0, 0, w, h, d->memdc, 0, 0, SRCCOPY);
	}
}

static void demo_write_report(Demo *d)
{
	gchar *dir = demo_dir();

	if (dir) {
		gchar *path = g_build_filename(dir, "demo-stack.log", NULL);
		gchar *body = g_strdup_printf(
			"demo application, cross built for Windows x86_64\n"
			"mode: %s\n"
			"glib   %u.%u.%u\n"
			"cairo  %s\n"
			"dlls beside the executable: %u\n"
			"timer ticks: %u\n"
			"paints: %u (cairo errors: %u)\n"
			"last cairo status: %s\n"
			"frames drawn: %u\n",
			d->self_test_frames ? "self-test" : "interactive",
			(guint) glib_major_version,
			(guint) glib_minor_version,
			(guint) glib_micro_version,
			cairo_version_string(), d->dll_count,
			d->ticks, d->paints, d->paint_errors,
			cairo_status_to_string(d->last_status), d->frames);
		GFile *file = g_file_new_for_path(path);
		GError *error = NULL;

				demo_trace("writing report to %s", path);
		if (!g_file_replace_contents(file, body, strlen(body), NULL, FALSE,
		                             G_FILE_CREATE_REPLACE_DESTINATION,
		                             NULL, NULL, &error)) {
			demo_trace("report failed: %s",
			           error ? error->message : "unknown error");
			g_printerr("cannot write %s: %s\n", path,
			           error ? error->message : "unknown error");
			g_clear_error(&error);
		}

		g_object_unref(file);
		g_free(body);
		g_free(path);
		g_free(dir);
	}
}

static gboolean demo_tick(gpointer data)
{
	Demo *d = data;

	d->phase += 0.006;
	d->frames++;
	d->ticks++;
	if (d->hwnd) {
		InvalidateRect(d->hwnd, NULL, FALSE);
	}
	if (d->ticks <= 3 || d->ticks % 10 == 0) {
		demo_trace("tick %u, visible %d, paints %u", d->ticks,
		           d->hwnd && IsWindowVisible(d->hwnd) ? 1 : 0, d->paints);
	}

	/* --self-test: stop by itself, the window still closes through
	 * WM_DESTROY, so the gio report is written exactly as in an
	 * interactive quit. */
	if (d->self_test_frames && d->ticks >= d->self_test_frames) {
		d->tick_id = 0;
		if (d->hwnd) {
			DestroyWindow(d->hwnd);
		}
		return G_SOURCE_REMOVE;
	}

	return G_SOURCE_CONTINUE;
}

static LRESULT CALLBACK demo_wndproc(HWND hwnd, UINT msg, WPARAM wparam,
                                     LPARAM lparam)
{
	Demo *d = (Demo *) GetWindowLongPtrW(hwnd, GWLP_USERDATA);

	switch (msg) {
	case WM_NCCREATE: {
		CREATESTRUCTW *cs = (CREATESTRUCTW *) lparam;
		SetWindowLongPtrW(hwnd, GWLP_USERDATA, (LONG_PTR) cs->lpCreateParams);
		return DefWindowProcW(hwnd, msg, wparam, lparam);
	}
	case WM_ERASEBKGND:
		return 1;
	case WM_SHOWWINDOW:
		demo_trace("WM_SHOWWINDOW %d", (int) wparam);
		return 0;
	case WM_PAINT: {
		demo_trace("WM_PAINT entered");
		PAINTSTRUCT ps;
		HDC hdc = BeginPaint(hwnd, &ps);
		RECT rc;

		GetClientRect(hwnd, &rc);
		demo_trace("WM_PAINT client %ld x %ld, data %s", (long) rc.right,
		           (long) rc.bottom, d ? "set" : "missing");
		if (d && rc.right > 0 && rc.bottom > 0) {
			demo_paint(d, hdc, rc.right, rc.bottom);
		}
		EndPaint(hwnd, &ps);
		return 0;
	}
	case WM_SIZE:
		if (d) {
			demo_release_buffer(d);
			InvalidateRect(hwnd, NULL, FALSE);
		}
		return 0;
	case WM_LBUTTONDOWN:
		SetCapture(hwnd);
		return 0;
	case WM_LBUTTONUP:
		ReleaseCapture();
		return 0;
	case WM_MOUSEMOVE:
		if (d && (wparam & MK_LBUTTON)) {
			RECT rc;
			GetClientRect(hwnd, &rc);
			if (rc.bottom > 1) {
				double a = 1.0 - (double) (short) HIWORD(lparam)
				                 / (double) rc.bottom;
				d->amplitude = CLAMP(a * 1.8, 0.05, 1.80);
				InvalidateRect(hwnd, NULL, FALSE);
			}
		}
		return 0;
	case WM_KEYDOWN:
		if (wparam == VK_ESCAPE) {
			DestroyWindow(hwnd);
		}
		return 0;
	case WM_DESTROY:
		demo_trace("WM_DESTROY after %u ticks, %u paints",
		           d ? d->ticks : 0, d ? d->paints : 0);
		if (d) {
			if (d->tick_id) {
				g_source_remove(d->tick_id);
				d->tick_id = 0;
			}
			demo_release_buffer(d);
			demo_write_report(d);
		}
		PostQuitMessage(0);
		return 0;
	}

	return DefWindowProcW(hwnd, msg, wparam, lparam);
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE previous, LPSTR command_line,
                   int show)
{
	WNDCLASSEXW wc;
	RECT rc;
	Demo *d = &demo;
	gchar *dir;
	MSG msg;
	int delete_pending = 0;

	(void) previous;

	/* --self-test[=N]: run N timer ticks, write the gio report and
	 * exit; without it the window behaves exactly as before. */
	if (command_line) {
		const char *opt = strstr(command_line, "--self-test");
		if (opt) {
			unsigned frames = DEMO_SELF_TEST_FRAMES;
			if (opt[11] == '=') {
				long n = strtol(opt + 12, NULL, 10);
				if (n > 0 && n <= 100000) {
					frames = (unsigned) n;
				}
			}
			d->self_test_frames = frames;
		}
	}

	demo_trace("start, command line: %s", command_line ? command_line : "");
	dir = demo_dir();
	demo_trace("module directory: %s", dir ? dir : "(unknown)");
	d->dll_count = demo_count_dlls(dir);
	d->amplitude = 1.0;
	demo_trace("%u DLLs beside the executable, self-test frames %u",
	           d->dll_count, d->self_test_frames);

	memset(&wc, 0, sizeof wc);
	wc.cbSize = sizeof wc;
	wc.style = CS_HREDRAW | CS_VREDRAW;
	wc.lpfnWndProc = demo_wndproc;
	wc.hInstance = instance;
	wc.hCursor = LoadCursorW(NULL, (LPCWSTR) IDC_ARROW);
	wc.hIcon = LoadIconW(NULL, (LPCWSTR) IDI_APPLICATION);
	wc.lpszClassName = L"ArdourCrossStackDemo";

	if (!RegisterClassExW(&wc)) {
		demo_trace("RegisterClassExW failed: %lu", GetLastError());
		g_free(dir);
		return 1;
	}
	demo_trace("window class registered");

	/* No AdjustWindowRect here: under Wine it returned a garbage top edge
	 * (the window then got an absurd height and never painted), and the size
	 * only decides the initial client area anyway. */
	rc.left = 0;
	rc.top = 0;
	rc.right = 960;
	rc.bottom = 560;
	demo_trace("window size %ld x %ld", (long) (rc.right - rc.left),
	           (long) (rc.bottom - rc.top));

	d->hwnd = CreateWindowExW(0, wc.lpszClassName,
	                          L"Ardour cross stack - demo application",
	                          WS_OVERLAPPEDWINDOW,
	                          CW_USEDEFAULT, CW_USEDEFAULT,
	                          rc.right - rc.left, rc.bottom - rc.top,
	                          NULL, NULL, instance, d);
	if (!d->hwnd) {
		demo_trace("CreateWindowExW failed: %lu", GetLastError());
		g_free(dir);
		return 1;
	}
	{
		RECT client;
		RECT window_rect;

		/* Set the geometry explicitly instead of trusting the size passed
		 * to CreateWindowExW: Wine 9 comes up with a nonsense client area
		 * that never paints, Wine 10 gets both right. */
		SetWindowPos(d->hwnd, NULL, 0, 0, rc.right - rc.left,
		             rc.bottom - rc.top, SWP_NOZORDER | SWP_NOACTIVATE);

		GetClientRect(d->hwnd, &client);
		GetWindowRect(d->hwnd, &window_rect);
		demo_trace("window %ld x %ld, client %ld x %ld",
		           (long) (window_rect.right - window_rect.left),
		           (long) (window_rect.bottom - window_rect.top),
		           (long) (client.right - client.left),
		           (long) (client.bottom - client.top));
	}

	d->tick_id = g_timeout_add(DEMO_TIMER_MS, demo_tick, d);

	ShowWindow(d->hwnd, show ? show : SW_SHOWDEFAULT);
	demo_trace("window shown, visible %d", IsWindowVisible(d->hwnd) ? 1 : 0);

	/* an invalidate issued before ShowWindow is dropped under Wine, so the
	 * first paint is requested after the window is visible */
	InvalidateRect(d->hwnd, NULL, TRUE);
	UpdateWindow(d->hwnd);
	demo_trace("first update done, paints %u", d->paints);

	/* A plain GetMessageW would block while the window is idle, and glib's
	 * timeout would never run. Wait for a window message *or* a short
	 * timeout, pump the messages, then let glib run its default context. */
	for (;;) {
		while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
			if (msg.message == WM_QUIT) {
				delete_pending = 1;
				break;
			}
			TranslateMessage(&msg);
			DispatchMessageW(&msg);
		}
		if (delete_pending) {
			break;
		}

		while (g_main_context_pending(NULL)) {
			g_main_context_iteration(NULL, FALSE);
		}

		MsgWaitForMultipleObjectsEx(0, NULL, DEMO_TIMER_MS, QS_ALLINPUT,
		                            MWMO_INPUTAVAILABLE);
	}
	demo_trace("message loop left after %u ticks", d->ticks);

	if (d->tick_id) {
		g_source_remove(d->tick_id);
		d->tick_id = 0;
	}

	g_free(dir);

	if (d->self_test_frames) {
		if (d->ticks < d->self_test_frames) {
			g_printerr("demo: self-test stopped early (%u of %u ticks)\n",
			           d->ticks, d->self_test_frames);
			return 1;
		}
		if (d->paint_errors || d->paints == 0 ||
		    d->last_status != CAIRO_STATUS_SUCCESS) {
			g_printerr("demo: self-test failed (paints %u, errors %u, "
			           "cairo %s)\n", d->paints, d->paint_errors,
			           cairo_status_to_string(d->last_status));
			return 1;
		}
	}

	return 0;
}
