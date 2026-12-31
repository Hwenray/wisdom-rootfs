/*
 * wisdom-camera: a small V4L2 raw-Bayer camera for the SM-P200.
 *
 * The two camera sensors on the tablet (S5K5E9 2592x1944 on CSIS0 and
 * S5K4HA 3264x2448 on CSIS1) only output 10-bit Bayer (V4L2 BA10 / GRBG):
 * the Exynos 7885 ISP has no mainline driver, so there is no YUV/JPEG stream
 * and standard camera apps (GNOME Snapshot, Webcamoid) cannot consume it.
 * This app captures the raw frames directly, does a bilinear demosaic in
 * software, applies simple auto exposure / grey-world white balance and
 * shows a preview with shutter and front/rear switch buttons. Photos are
 * saved as JPEG (falling back to PNG) in ~/Pictures/Camera.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include <glib.h>
#include <glib/gstdio.h>
#include <gtk/gtk.h>
#include <gdk-pixbuf/gdk-pixbuf.h>

#define DEV_COUNT 2
#define NBUF 4
#define BLACK 64.0
#define WHITE 1023.0
#define PREVIEW_FPS 15

struct dev_info {
	const char *path;
	const char *subdev;
	const char *label;
};

/* CSIS1 is the 8 MP rear sensor (s5k4ha @ v4l-subdev1), CSIS0 the 5 MP
 * front one (s5k5e9 @ v4l-subdev0). */
static const struct dev_info devices[DEV_COUNT] = {
	{ "/dev/video2", "/dev/v4l-subdev1", "后置" },
	{ "/dev/video1", "/dev/v4l-subdev0", "前置" },
};

typedef struct {
	int fd;
	int w, h, stride;      /* stride in uint16 pixels */
	int step;              /* preview decimation (even) */
	int pw, ph;            /* preview size */
	void *bufs[NBUF];
	size_t lens[NBUF];
	unsigned nbufs;

	GThread *thread;
	volatile int quit;
	volatile int want_photo;

	pthread_mutex_t lock;
	uint8_t *prev;         /* latest preview RGB, protected by lock */
	unsigned seq;
	int has_prev;

	double gain;
	double awb_r, awb_b;

	int subdev_fd;
	int exp_val, exp_min, exp_max;
	int again_val, again_min, again_max;
	int frame_no;
	unsigned rxframes;
	unsigned dbg_tick;

	int dev_idx;
	int ok;
	char err[256];
} Cam;

static Cam cam;

static GtkWidget *draw_area;
static GtkWidget *status_label;
static GtkWidget *shoot_btn;
static GtkWidget *switch_btn;
static GdkPixbuf *preview_pb;
static int preview_w, preview_h;
static unsigned last_seq;
static guint status_gen;
static char dev_text[128];

typedef struct {
	uint8_t *rgb;
	int w, h;
} PhotoResult;

static int xioctl(int fd, unsigned long req, void *arg)
{
	int r;

	do {
		r = ioctl(fd, req, arg);
	} while (r == -1 && errno == EINTR);
	return r;
}

static uint8_t gamma_lut[1024];

static void build_gamma_lut(void)
{
	for (int i = 0; i < 1024; i++) {
		double y = pow((double)i / 1023.0, 1.0 / 2.2) * 255.0 + 0.5;

		gamma_lut[i] = (uint8_t)(y < 0 ? 0 : y > 255 ? 255 : y);
	}
}

static void build_lut(uint8_t *lut, double gain)
{
	for (int i = 0; i < 1024; i++) {
		double x = ((double)i - BLACK) / (WHITE - BLACK);
		int idx;

		if (x < 0)
			x = 0;
		x *= gain;
		if (x > 1)
			x = 1;
		idx = (int)(x * 1023.0 + 0.5);
		lut[i] = gamma_lut[idx];
	}
}

static void set_device_text(void)
{
	snprintf(dev_text, sizeof dev_text, "%s · %dx%d",
		 devices[cam.dev_idx].label, cam.w, cam.h);
}

static void set_status_temp(const char *text, int seconds);

static gboolean status_reset_cb(gpointer data)
{
	if (GPOINTER_TO_UINT(data) != status_gen)
		return G_SOURCE_REMOVE;
	gtk_label_set_text(GTK_LABEL(status_label), dev_text);
	return G_SOURCE_REMOVE;
}

static void set_status_temp(const char *text, int seconds)
{
	guint gen;

	status_gen++;
	gen = status_gen;
	gtk_label_set_text(GTK_LABEL(status_label), text);
	if (seconds > 0)
		g_timeout_add_seconds(seconds, status_reset_cb,
				      GUINT_TO_POINTER(gen));
}

static void free_rgb_cb(guchar *pixels, gpointer data)
{
	(void)data;
	g_free(pixels);
}

static void demosaic_full(const uint16_t *raw, int w, int h, int stride,
			  const uint8_t *lr, const uint8_t *lg,
			  const uint8_t *lb, uint8_t *out)
{
	for (int y = 0; y < h; y++) {
		int ym = y > 0 ? y - 1 : y;
		int yp = y + 1 < h ? y + 1 : y;
		const uint16_t *rm = raw + (size_t)ym * stride;
		const uint16_t *r0 = raw + (size_t)y * stride;
		const uint16_t *rp = raw + (size_t)yp * stride;
		uint8_t *dst = out + (size_t)y * w * 3;

		for (int x = 0; x < w; x++) {
			int xm = x > 0 ? x - 1 : x;
			int xp = x + 1 < w ? x + 1 : x;
			unsigned r, g, b;

			if (!(y & 1) && !(x & 1)) {
				/* G site on a GRBG row */
				g = r0[x];
				r = (r0[xm] + r0[xp]) >> 1;
				b = (rm[x] + rp[x]) >> 1;
			} else if (!(y & 1)) {
				/* R site */
				r = r0[x];
				g = (r0[xm] + r0[xp] + rm[x] + rp[x]) >> 2;
				b = (rm[xm] + rm[xp] + rp[xm] + rp[xp]) >> 2;
			} else if (!(x & 1)) {
				/* B site */
				b = r0[x];
				g = (r0[xm] + r0[xp] + rm[x] + rp[x]) >> 2;
				r = (rm[xm] + rm[xp] + rp[xm] + rp[xp]) >> 2;
			} else {
				/* G site on a BGBG row */
				g = r0[x];
				r = (rm[x] + rp[x]) >> 1;
				b = (r0[xm] + r0[xp]) >> 1;
			}
			dst[0] = lr[r > 1023 ? 1023 : r];
			dst[1] = lg[g > 1023 ? 1023 : g];
			dst[2] = lb[b > 1023 ? 1023 : b];
			dst += 3;
		}
	}
}

static gboolean photo_done_cb(gpointer data)
{
	PhotoResult *res = data;
	GdkPixbuf *pb;
	char *dir, *path;
	char name[64];
	time_t t;
	struct tm tmv;
	GError *err = NULL;
	gboolean ok;
	int w = res->w, h = res->h;

	pb = gdk_pixbuf_new_from_data(res->rgb, GDK_COLORSPACE_RGB, FALSE, 8,
				      w, h, w * 3, free_rgb_cb, NULL);
	dir = g_build_filename(g_get_home_dir(), "Pictures", "Camera", NULL);
	g_mkdir_with_parents(dir, 0755);
	t = time(NULL);
	localtime_r(&t, &tmv);
	strftime(name, sizeof name, "IMG_%Y%m%d_%H%M%S", &tmv);
	path = g_strdup_printf("%s/%s.jpg", dir, name);
	ok = gdk_pixbuf_save(pb, path, "jpeg", &err, "quality", "90", NULL);
	if (!ok) {
		char *p2;

		g_clear_error(&err);
		p2 = g_strdup_printf("%s/%s.png", dir, name);
		ok = gdk_pixbuf_save(pb, p2, "png", &err, NULL);
		if (ok) {
			g_free(path);
			path = p2;
		} else {
			g_free(p2);
		}
	}
	if (ok) {
		char *base = g_path_get_basename(path);

		snprintf(cam.err, sizeof cam.err, "已保存 %s", base);
		set_status_temp(cam.err, 3);
		fprintf(stderr, "wisdom-camera: saved %s\n", path);
		g_free(base);
	} else {
		snprintf(cam.err, sizeof cam.err, "保存失败: %s",
			 err ? err->message : "unknown");
		set_status_temp(cam.err, 5);
		fprintf(stderr, "wisdom-camera: save failed: %s\n",
			err ? err->message : "unknown");
		g_clear_error(&err);
	}
	if (shoot_btn)
		gtk_widget_set_sensitive(shoot_btn, TRUE);
	if (switch_btn)
		gtk_widget_set_sensitive(switch_btn, TRUE);
	g_object_unref(pb);
	g_free(dir);
	g_free(path);
	g_free(res);
	return G_SOURCE_REMOVE;
}

static void set_ctrl(int fd, unsigned int id, int value)
{
	struct v4l2_control ctrl = { .id = id, .value = value };

	if (xioctl(fd, VIDIOC_S_CTRL, &ctrl) < 0)
		fprintf(stderr, "wisdom-camera: S_CTRL 0x%x=%d: %s\n",
			id, value, strerror(errno));
}

static void ae_update(Cam *c, double avg)
{
	const double target = 0.16;
	double ratio;
	int ng, ne;

	if (c->subdev_fd < 0 || c->again_max <= c->again_min)
		return;
	if (avg < 0.0001)
		avg = 0.0001;
	ratio = target / avg;
	if (ratio > 1.18)
		ratio = 1.18;
	if (ratio < 0.85)
		ratio = 0.85;
	ng = (int)(c->again_val * ratio + 0.5);
	ne = c->exp_val;
	if (ng > c->again_max) {
		ng = c->again_max;
		if (avg < target * 0.75)
			ne = c->exp_val * 115 / 100;
	} else if (ng < c->again_min) {
		ng = c->again_min;
		if (avg > target * 1.25)
			ne = c->exp_val * 85 / 100;
	}
	if (ng > c->again_max)
		ng = c->again_max;
	if (ng < c->again_min)
		ng = c->again_min;
	if (ne > c->exp_max)
		ne = c->exp_max;
	if (ne < c->exp_min)
		ne = c->exp_min;
	if (ng != c->again_val) {
		set_ctrl(c->subdev_fd, V4L2_CID_ANALOGUE_GAIN, ng);
		c->again_val = ng;
	}
	if (ne != c->exp_val) {
		set_ctrl(c->subdev_fd, V4L2_CID_EXPOSURE, ne);
		c->exp_val = ne;
	}
}

static gpointer cam_thread(gpointer data)
{
	Cam *c = data;
	size_t psz = (size_t)c->pw * c->ph * 3;
	uint8_t *frame = g_malloc(psz);
	uint8_t lr[1024], lg[1024], lb[1024];
	int stride = c->stride / 2;
	uint16_t *rbuf = g_malloc((size_t)stride * 3 * 2);
	struct pollfd pfd = { .fd = c->fd, .events = POLLIN };
	gboolean dbg = g_getenv("WISDOM_CAMERA_DEBUG") != NULL;
	gint64 dbg_t = g_get_monotonic_time();
	int dbg_n = 0;

	while (!c->quit) {
		struct v4l2_buffer b = { 0 };
		uint16_t *raw;
		double sr = 0, sg = 0, sb = 0;
		long cnt = 0;
		int pr;

		pr = poll(&pfd, 1, 200);
		if (pr <= 0)
			continue;
		if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))
			break;
		if (!(pfd.revents & POLLIN))
			continue;

		b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
		b.memory = V4L2_MEMORY_MMAP;
		if (xioctl(c->fd, VIDIOC_DQBUF, &b) < 0) {
			if (errno == EAGAIN)
				continue;
			fprintf(stderr, "wisdom-camera: DQBUF: %s\n",
				strerror(errno));
			break;
		}
		if (b.index >= c->nbufs) {
			fprintf(stderr, "wisdom-camera: bad buffer index\n");
			break;
		}
		raw = c->bufs[b.index];
		c->rxframes++;
		if ((c->rxframes % 3) != 0 && !c->want_photo) {
			b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
			b.memory = V4L2_MEMORY_MMAP;
			if (xioctl(c->fd, VIDIOC_QBUF, &b) < 0)
				break;
			continue;
		}

		build_lut(lr, c->gain * c->awb_r);
		build_lut(lg, c->gain);
		build_lut(lb, c->gain * c->awb_b);

		for (int oy = 0; oy < c->ph; oy++) {
			int sy = oy * c->step;
			const uint16_t *row, *up, *dn;
			uint8_t *dst = frame + (size_t)oy * c->pw * 3;

			if (sy < 2)
				sy = 2;
			if (sy > c->h - 2)
				sy = c->h - 2;
			memcpy(rbuf, raw + (size_t)(sy - 1) * stride,
			       (size_t)stride * 2);
			memcpy(rbuf + stride, raw + (size_t)sy * stride,
			       (size_t)stride * 2);
			memcpy(rbuf + 2 * stride, raw + (size_t)(sy + 1) * stride,
			       (size_t)stride * 2);
			row = rbuf + stride;
			up = rbuf;
			dn = rbuf + 2 * stride;
			for (int ox = 0; ox < c->pw; ox++) {
				int sx = ox * c->step;
				unsigned g, r, bl;
				double nr, ng, nb;

				if (sx < 2)
					sx = 2;
				if (sx > c->w - 2)
					sx = c->w - 2;
				g = row[sx];
				r = (row[sx - 1] + row[sx + 1]) >> 1;
				bl = (up[sx] + dn[sx]) >> 1;
				if (!(ox & 1) && !(oy & 1)) {
					nr = r > BLACK ? (r - BLACK) / (WHITE - BLACK) : 0;
					ng = g > BLACK ? (g - BLACK) / (WHITE - BLACK) : 0;
					nb = bl > BLACK ? (bl - BLACK) / (WHITE - BLACK) : 0;
					sr += nr;
					sg += ng;
					sb += nb;
					cnt++;
				}
				dst[0] = lr[r > 1023 ? 1023 : r];
				dst[1] = lg[g > 1023 ? 1023 : g];
				dst[2] = lb[bl > 1023 ? 1023 : bl];
				dst += 3;
			}
		}

		if (cnt > 0) {
			double mr = sr / cnt, mg = sg / cnt, mb = sb / cnt;
			double avg = (mr + mg + mb) / 3.0;
			double want = 0.16 / (avg > 0.0008 ? avg : 0.0008);
			double wr, wb;

			if (want < 0.6)
				want = 0.6;
			if (want > 16.0)
				want = 16.0;
			c->gain = 0.90 * c->gain + 0.10 * want;
			wr = mg / (mr > 0.0008 ? mr : 0.0008);
			wb = mg / (mb > 0.0008 ? mb : 0.0008);
			wr = wr < 0.5 ? 0.5 : wr > 3.0 ? 3.0 : wr;
			wb = wb < 0.5 ? 0.5 : wb > 3.0 ? 3.0 : wb;
			c->awb_r = 0.96 * c->awb_r + 0.04 * wr;
			c->awb_b = 0.96 * c->awb_b + 0.04 * wb;
			if ((++c->frame_no & 3) == 0)
				ae_update(c, avg);
		}

		pthread_mutex_lock(&c->lock);
		if (!c->prev)
			c->prev = g_malloc(psz);
		memcpy(c->prev, frame, psz);
		c->seq++;
		c->has_prev = 1;
		pthread_mutex_unlock(&c->lock);

		if (c->want_photo) {
			PhotoResult *res;

			c->want_photo = 0;
			uint16_t *cached = g_malloc((size_t)c->h * stride * 2);

			memcpy(cached, raw, (size_t)c->h * stride * 2);
			res = g_new0(PhotoResult, 1);
			res->w = c->w;
			res->h = c->h;
			res->rgb = g_malloc((size_t)c->w * c->h * 3);
			demosaic_full(cached, c->w, c->h, stride, lr, lg, lb,
				      res->rgb);
			g_free(cached);
			g_idle_add(photo_done_cb, res);
		}

		b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
		b.memory = V4L2_MEMORY_MMAP;
		if (xioctl(c->fd, VIDIOC_QBUF, &b) < 0) {
			fprintf(stderr, "wisdom-camera: QBUF: %s\n",
				strerror(errno));
			break;
		}
		if (dbg) {
			dbg_n++;
			if (++c->dbg_tick >= 30) {
				gint64 now = g_get_monotonic_time();

				c->dbg_tick = 0;
				fprintf(stderr,
					"wisdom-camera: %d preview frames in %.2fs (%.1f fps), gain=%d exp=%d\n",
					dbg_n, (now - dbg_t) / 1e6,
					dbg_n * 1e6 / (now - dbg_t),
					c->again_val, c->exp_val);
				dbg_n = 0;
				dbg_t = now;
			}
		}
	}
	g_free(rbuf);
	g_free(frame);
	return NULL;
}

static void close_camera(void)
{
	if (!cam.ok && cam.fd <= 0) {
		pthread_mutex_lock(&cam.lock);
		g_free(cam.prev);
		cam.prev = NULL;
		cam.has_prev = 0;
		pthread_mutex_unlock(&cam.lock);
		return;
	}
	if (cam.thread) {
		cam.quit = 1;
		g_thread_join(cam.thread);
		cam.thread = NULL;
	}
	if (cam.fd > 0) {
		enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;

		xioctl(cam.fd, VIDIOC_STREAMOFF, &type);
	}
	for (unsigned i = 0; i < cam.nbufs; i++) {
		if (cam.bufs[i] && cam.bufs[i] != MAP_FAILED)
			munmap(cam.bufs[i], cam.lens[i]);
		cam.bufs[i] = NULL;
	}
	if (cam.fd > 0)
		close(cam.fd);
	cam.fd = -1;
	if (cam.subdev_fd > 0)
		close(cam.subdev_fd);
	cam.subdev_fd = -1;
	cam.nbufs = 0;
	cam.ok = 0;
	pthread_mutex_lock(&cam.lock);
	g_free(cam.prev);
	cam.prev = NULL;
	cam.has_prev = 0;
	pthread_mutex_unlock(&cam.lock);
}

static int start_camera(int idx)
{
	const char *path = devices[idx].path;
	struct v4l2_capability cap = { 0 };
	struct v4l2_format fmt = { 0 };
	struct v4l2_requestbuffers req = { 0 };
	enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;

	close_camera();
	cam.dev_idx = idx;
	cam.err[0] = '\0';
	cam.fd = open(path, O_RDWR | O_NONBLOCK);
	if (cam.fd < 0) {
		snprintf(cam.err, sizeof cam.err, "打开 %s 失败: %s", path,
			 strerror(errno));
		return -1;
	}
	if (xioctl(cam.fd, VIDIOC_QUERYCAP, &cap) < 0) {
		snprintf(cam.err, sizeof cam.err, "QUERYCAP 失败: %s",
			 strerror(errno));
		goto fail;
	}
	fmt.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
	if (xioctl(cam.fd, VIDIOC_G_FMT, &fmt) < 0) {
		snprintf(cam.err, sizeof cam.err, "G_FMT 失败: %s",
			 strerror(errno));
		goto fail;
	}
	if (fmt.fmt.pix.pixelformat != V4L2_PIX_FMT_SGRBG10) {
		snprintf(cam.err, sizeof cam.err,
			 "不支持的像素格式 0x%08x（需要 BA10）",
			 fmt.fmt.pix.pixelformat);
		goto fail;
	}
	cam.w = fmt.fmt.pix.width;
	cam.h = fmt.fmt.pix.height;
	cam.stride = fmt.fmt.pix.bytesperline
			     ? (int)fmt.fmt.pix.bytesperline : cam.w * 2;
	cam.step = cam.w >= 3000 ? 8 : 6;
	cam.pw = cam.w / cam.step;
	cam.ph = cam.h / cam.step;

	cam.subdev_fd = open(devices[idx].subdev, O_RDWR);
	cam.exp_val = cam.exp_min = cam.exp_max = 0;
	cam.again_val = cam.again_min = cam.again_max = 0;
	if (cam.subdev_fd > 0) {
		struct v4l2_queryctrl qc;
		struct v4l2_control gc;

		memset(&qc, 0, sizeof qc);
		qc.id = V4L2_CID_EXPOSURE;
		if (xioctl(cam.subdev_fd, VIDIOC_QUERYCTRL, &qc) == 0 &&
		    !(qc.flags & V4L2_CTRL_FLAG_DISABLED)) {
			cam.exp_min = qc.minimum;
			cam.exp_max = qc.maximum;
		}
		memset(&gc, 0, sizeof gc);
		gc.id = V4L2_CID_EXPOSURE;
		if (xioctl(cam.subdev_fd, VIDIOC_G_CTRL, &gc) == 0)
			cam.exp_val = gc.value;
		if (cam.exp_max <= cam.exp_min) {
			cam.exp_val = cam.exp_min = cam.exp_max = 0;
		} else {
			int e = cam.exp_val * 3 / 2;

			if (e > cam.exp_max)
				e = cam.exp_max;
			set_ctrl(cam.subdev_fd, V4L2_CID_EXPOSURE, e);
			cam.exp_val = e;
		}

		memset(&qc, 0, sizeof qc);
		qc.id = V4L2_CID_ANALOGUE_GAIN;
		if (xioctl(cam.subdev_fd, VIDIOC_QUERYCTRL, &qc) == 0 &&
		    !(qc.flags & V4L2_CTRL_FLAG_DISABLED)) {
			cam.again_min = qc.minimum;
			cam.again_max = qc.maximum;
		}
		memset(&gc, 0, sizeof gc);
		gc.id = V4L2_CID_ANALOGUE_GAIN;
		if (xioctl(cam.subdev_fd, VIDIOC_G_CTRL, &gc) == 0)
			cam.again_val = gc.value;
		if (cam.again_max > cam.again_min) {
			int g = cam.again_val * 3;

			if (g > cam.again_max)
				g = cam.again_max;
			if (g < cam.again_min)
				g = cam.again_min;
			set_ctrl(cam.subdev_fd, V4L2_CID_ANALOGUE_GAIN, g);
			cam.again_val = g;
		}
	}

	req.count = NBUF;
	req.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
	req.memory = V4L2_MEMORY_MMAP;
	if (xioctl(cam.fd, VIDIOC_REQBUFS, &req) < 0 || req.count < 1) {
		snprintf(cam.err, sizeof cam.err, "REQBUFS 失败: %s",
			 strerror(errno));
		goto fail;
	}
	cam.nbufs = req.count;
	for (unsigned i = 0; i < cam.nbufs; i++) {
		struct v4l2_buffer b = { 0 };

		b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
		b.memory = V4L2_MEMORY_MMAP;
		b.index = i;
		if (xioctl(cam.fd, VIDIOC_QUERYBUF, &b) < 0) {
			snprintf(cam.err, sizeof cam.err,
				 "QUERYBUF 失败: %s", strerror(errno));
			goto fail;
		}
		cam.bufs[i] = mmap(NULL, b.length, PROT_READ | PROT_WRITE,
				   MAP_SHARED, cam.fd, b.m.offset);
		if (cam.bufs[i] == MAP_FAILED) {
			cam.bufs[i] = NULL;
			snprintf(cam.err, sizeof cam.err, "mmap 失败: %s",
				 strerror(errno));
			goto fail;
		}
		cam.lens[i] = b.length;
	}
	for (unsigned i = 0; i < cam.nbufs; i++) {
		struct v4l2_buffer b = { 0 };

		b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
		b.memory = V4L2_MEMORY_MMAP;
		b.index = i;
		if (xioctl(cam.fd, VIDIOC_QBUF, &b) < 0) {
			snprintf(cam.err, sizeof cam.err, "QBUF 失败: %s",
				 strerror(errno));
			goto fail;
		}
	}
	if (xioctl(cam.fd, VIDIOC_STREAMON, &type) < 0) {
		snprintf(cam.err, sizeof cam.err, "STREAMON 失败: %s",
			 strerror(errno));
		goto fail;
	}

	cam.gain = 1.2;
	cam.awb_r = 1.0;
	cam.awb_b = 1.0;
	cam.frame_no = 0;
	cam.quit = 0;
	cam.want_photo = 0;
	cam.ok = 1;
	cam.thread = g_thread_new("wisdom-camera", cam_thread, &cam);
	set_device_text();
	return 0;

fail:
	close_camera();
	return -1;
}

static gboolean on_draw(GtkWidget *w, cairo_t *cr, gpointer data)
{
	int aw = gtk_widget_get_allocated_width(w);
	int ah = gtk_widget_get_allocated_height(w);

	(void)data;
	cairo_set_source_rgb(cr, 0, 0, 0);
	cairo_paint(cr);
	if (!preview_pb)
		return TRUE;
	int pw = gdk_pixbuf_get_width(preview_pb);
	int ph = gdk_pixbuf_get_height(preview_pb);
	double s = fmin((double)aw / pw, (double)ah / ph);
	double dx = (aw - pw * s) / 2.0;
	double dy = (ah - ph * s) / 2.0;

	cairo_save(cr);
	if (cam.dev_idx == 1) {
		/* mirror the front camera preview */
		cairo_translate(cr, dx + pw * s, dy);
		cairo_scale(cr, -s, s);
	} else {
		cairo_translate(cr, dx, dy);
		cairo_scale(cr, s, s);
	}
	gdk_cairo_set_source_pixbuf(cr, preview_pb, 0, 0);
	cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST);
	cairo_paint(cr);
	cairo_restore(cr);
	return TRUE;
}

static gboolean preview_tick(gpointer data)
{
	int updated = 0;

	(void)data;
	pthread_mutex_lock(&cam.lock);
	if (cam.has_prev && cam.prev && cam.seq != last_seq) {
		int pw = cam.pw, ph = cam.ph;

		if (!preview_pb || preview_w != pw || preview_h != ph) {
			if (preview_pb)
				g_object_unref(preview_pb);
			preview_pb = gdk_pixbuf_new(GDK_COLORSPACE_RGB, FALSE, 8,
						    pw, ph);
			preview_w = pw;
			preview_h = ph;
		}
		if (preview_pb) {
			int rs = gdk_pixbuf_get_rowstride(preview_pb);
			guchar *px = gdk_pixbuf_get_pixels(preview_pb);

			if (rs == pw * 3) {
				memcpy(px, cam.prev, (size_t)pw * ph * 3);
			} else {
				for (int y = 0; y < ph; y++)
					memcpy(px + (size_t)y * rs,
					       cam.prev + (size_t)y * pw * 3,
					       pw * 3);
			}
			last_seq = cam.seq;
			updated = 1;
		}
	}
	pthread_mutex_unlock(&cam.lock);
	if (updated && draw_area)
		gtk_widget_queue_draw(draw_area);
	return G_SOURCE_CONTINUE;
}

static void on_shoot(GtkButton *btn, gpointer data)
{
	(void)btn;
	(void)data;
	if (!cam.ok)
		return;
	cam.want_photo = 1;
	set_status_temp("拍摄中…", 5);
	gtk_widget_set_sensitive(shoot_btn, FALSE);
	gtk_widget_set_sensitive(switch_btn, FALSE);
}

static void on_switch(GtkButton *btn, gpointer data)
{
	int next = 1 - cam.dev_idx;

	(void)btn;
	(void)data;
	gtk_widget_set_sensitive(shoot_btn, FALSE);
	gtk_widget_set_sensitive(switch_btn, FALSE);
	while (gtk_events_pending())
		gtk_main_iteration();
	if (start_camera(next) == 0) {
		gtk_widget_set_sensitive(shoot_btn, TRUE);
		gtk_widget_set_sensitive(switch_btn, TRUE);
		set_status_temp(dev_text, 2);
	} else {
		set_status_temp(cam.err, 4);
		/* try to come back to the previous camera */
		if (start_camera(1 - next) == 0) {
			gtk_widget_set_sensitive(shoot_btn, TRUE);
			gtk_widget_set_sensitive(switch_btn, TRUE);
		}
	}
}

int main(int argc, char **argv)
{
	GtkWidget *win, *overlay, *bar;
	GtkCssProvider *css;

	pthread_mutex_init(&cam.lock, NULL);
	cam.fd = -1;
	build_gamma_lut();
	gtk_init(&argc, &argv);

	win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
	gtk_window_set_title(GTK_WINDOW(win), "相机 (Wisdom)");
	gtk_window_set_default_size(GTK_WINDOW(win), 1280, 800);
	gtk_window_maximize(GTK_WINDOW(win));
	g_signal_connect(win, "destroy", G_CALLBACK(gtk_main_quit), NULL);

	overlay = gtk_overlay_new();
	gtk_container_add(GTK_CONTAINER(win), overlay);

	draw_area = gtk_drawing_area_new();
	gtk_widget_set_hexpand(draw_area, TRUE);
	gtk_widget_set_vexpand(draw_area, TRUE);
	gtk_widget_set_app_paintable(draw_area, TRUE);
	g_signal_connect(draw_area, "draw", G_CALLBACK(on_draw), NULL);
	gtk_container_add(GTK_CONTAINER(overlay), draw_area);

	bar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 22);
	gtk_widget_set_halign(bar, GTK_ALIGN_CENTER);
	gtk_widget_set_valign(bar, GTK_ALIGN_END);
	gtk_widget_set_margin_bottom(bar, 30);
	switch_btn = gtk_button_new_with_label("切换");
	shoot_btn = gtk_button_new_with_label("拍照");
	gtk_style_context_add_class(gtk_widget_get_style_context(switch_btn),
				    "cam");
	gtk_style_context_add_class(gtk_widget_get_style_context(shoot_btn),
				    "shoot");
	g_signal_connect(switch_btn, "clicked", G_CALLBACK(on_switch), NULL);
	g_signal_connect(shoot_btn, "clicked", G_CALLBACK(on_shoot), NULL);
	gtk_box_pack_start(GTK_BOX(bar), switch_btn, FALSE, FALSE, 0);
	gtk_box_pack_start(GTK_BOX(bar), shoot_btn, FALSE, FALSE, 0);
	gtk_overlay_add_overlay(GTK_OVERLAY(overlay), bar);

	status_label = gtk_label_new("正在打开相机…");
	gtk_widget_set_halign(status_label, GTK_ALIGN_CENTER);
	gtk_widget_set_valign(status_label, GTK_ALIGN_START);
	gtk_widget_set_margin_top(status_label, 16);
	gtk_style_context_add_class(gtk_widget_get_style_context(status_label),
				    "status");
	gtk_overlay_add_overlay(GTK_OVERLAY(overlay), status_label);

	css = gtk_css_provider_new();
	gtk_css_provider_load_from_data(css,
		"window { background-color: black; }\n"
		"button.cam { min-width: 110px; min-height: 56px;"
		" border-radius: 28px; padding: 0 18px;"
		" background-image: none; background-color: rgba(25,25,25,0.72);"
		" color: #fff; border: 1px solid rgba(255,255,255,0.4);"
		" font-size: 18px; box-shadow: none; }\n"
		"button.shoot { min-width: 96px; min-height: 96px;"
		" border-radius: 48px; padding: 0; background-image: none;"
		" background-color: #ffffff; color: #222;"
		" border: 4px solid rgba(255,255,255,0.55); font-size: 18px;"
		" box-shadow: none; }\n"
		"button.shoot:active { background-color: #cccccc; }\n"
		"label.status { background-color: rgba(0,0,0,0.6);"
		" color: #ffffff; padding: 8px 16px; border-radius: 10px;"
		" font-size: 15px; }\n",
		-1, NULL);
	gtk_style_context_add_provider_for_screen(gdk_screen_get_default(),
		GTK_STYLE_PROVIDER(css),
		GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
	g_object_unref(css);

	gtk_widget_show_all(win);
	if (start_camera(0) == 0) {
		set_status_temp(dev_text, 2);
	} else {
		set_status_temp(cam.err, 8);
		if (start_camera(1) == 0)
			set_status_temp(dev_text, 2);
	}
	g_timeout_add(1000 / PREVIEW_FPS, preview_tick, NULL);
	gtk_main();
	close_camera();
	if (preview_pb)
		g_object_unref(preview_pb);
	return 0;
}
