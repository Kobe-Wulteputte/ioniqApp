/*
 * ioniqtermd.c - Hardened static localhost PTY + VT100/ANSI terminal daemon for Gen5W_L.
 *
 * Listens ONLY on 127.0.0.1:8788 (override with -p PORT).
 * Runs a real Linux PTY (/dev/ptmx) with /bin/bash, maintains a full VT100/ANSI
 * cell grid (UTF-8, SGR 16/256/24-bit colors, cursor motion, erase, alt-screen),
 * and serves rich-text HTML snapshots to Qt 5.4 QML over HTTP/1.0.
 */
#define _GNU_SOURCE

#include <arpa/inet.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <pty.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define DEFAULT_PORT 8788
#define MAX_COLS     160
#define MAX_ROWS     50
#define DEF_COLS     106
#define DEF_ROWS     22
#define MAX_CSI_P    16

typedef struct {
    uint32_t ch;
    uint32_t fg;    /* 0 = default, else 0x01RRGGBB */
    uint32_t bg;    /* 0 = default, else 0x01RRGGBB */
    uint8_t  bold;
    uint8_t  rev;
} Cell;

typedef struct {
    int cols, rows;
    int cx, cy;
    int saved_cx, saved_cy;
    int scroll_top, scroll_bot;
    uint32_t cur_fg, cur_bg;
    uint8_t  cur_bold, cur_rev;
    int in_alt;
    Cell main_buf[MAX_ROWS][MAX_COLS];
    Cell alt_buf[MAX_ROWS][MAX_COLS];
    int main_cx, main_cy;

    /* Parser state */
    int state;      /* 0=normal, 1=ESC, 2=CSI, 3=OSC, 4=OSC_ESC, 5=CHARSET */
    int csi_priv;
    int csi_params[MAX_CSI_P];
    int csi_nparam;
    int csi_cur;
    int csi_has_cur;

    /* UTF-8 decoder with overlong rejection */
    uint32_t utf8_cp;
    uint32_t utf8_min;
    int utf8_rem;

    unsigned long seq;
} Term;

static Term g_term;
static int g_pty_fd = -1;
static pid_t g_child_pid = -1;
static pid_t g_child_pgid = -1;
static int g_child_alive = 0;

static const uint32_t ANSI16[16] = {
    0x1E293B, 0xEF4444, 0x22C55E, 0xEAB308,
    0x3B82F6, 0xC084FC, 0x06B6D4, 0xCBD5E1,
    0x64748B, 0xF87171, 0x4ADE80, 0xFDE047,
    0x60A5FA, 0xE879F9, 0x22D3EE, 0xF8FAFC
};

static int64_t monotonic_ms(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0;
    return (int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000);
}

static void set_cloexec(int fd) {
    if (fd < 0) return;
    int fl = fcntl(fd, F_GETFD, 0);
    if (fl >= 0) fcntl(fd, F_SETFD, fl | FD_CLOEXEC);
}

static void close_fds_from(int min_fd) {
    DIR *d = opendir("/proc/self/fd");
    if (d) {
        int dfd = dirfd(d);
        struct dirent *de;
        while ((de = readdir(d)) != NULL) {
            if (de->d_name[0] < '0' || de->d_name[0] > '9') continue;
            int fd = atoi(de->d_name);
            if (fd >= min_fd && fd != dfd) {
                close(fd);
            }
        }
        closedir(d);
        return;
    }
    long maxfd = sysconf(_SC_OPEN_MAX);
    if (maxfd < 256) maxfd = 256;
    if (maxfd > 65536) maxfd = 65536;
    for (int fd = min_fd; fd < (int)maxfd; fd++) {
        close(fd);
    }
}

static int clamp_int(int v, int lo, int hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static int write_pty_bounded(int fd, const char *buf, size_t len, int timeout_ms) {
    size_t off = 0;
    int64_t deadline = monotonic_ms() + timeout_ms;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n > 0) {
            off += (size_t)n;
            continue;
        }
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            int64_t rem = deadline - monotonic_ms();
            if (rem <= 0) return -1;
            struct pollfd pfd = { fd, POLLOUT, 0 };
            int rc = poll(&pfd, 1, (int)rem);
            if (rc <= 0) {
                if (rc < 0 && errno == EINTR) continue;
                return -1;
            }
            continue;
        }
        return -1;
    }
    return 0;
}

static uint32_t color256_to_rgb(int idx) {
    if (idx < 0) idx = 0;
    if (idx < 16) return 0x01000000u | ANSI16[idx];
    if (idx < 232) {
        int n = idx - 16;
        int r = (n / 36); r = r ? (55 + r * 40) : 0;
        int g = ((n / 6) % 6); g = g ? (55 + g * 40) : 0;
        int b = (n % 6); b = b ? (55 + b * 40) : 0;
        return 0x01000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
    }
    int v = 8 + (idx - 232) * 10;
    if (v > 255) v = 255;
    return 0x01000000u | ((uint32_t)v << 16) | ((uint32_t)v << 8) | (uint32_t)v;
}

static Cell (*active_buf(Term *t))[MAX_COLS] {
    return t->in_alt ? t->alt_buf : t->main_buf;
}

static Cell blank_cell(const Term *t) {
    Cell c;
    c.ch = ' ';
    c.fg = 0;
    c.bg = t->cur_bg;
    c.bold = 0;
    c.rev = 0;
    return c;
}

static void clear_row(Term *t, int r, int c0, int c1) {
    if (r < 0 || r >= t->rows) return;
    if (c0 < 0) c0 = 0;
    if (c1 > t->cols) c1 = t->cols;
    Cell (*b)[MAX_COLS] = active_buf(t);
    Cell bc = blank_cell(t);
    for (int c = c0; c < c1; c++) b[r][c] = bc;
}

static void clear_screen(Term *t) {
    for (int r = 0; r < t->rows; r++) clear_row(t, r, 0, t->cols);
}

static void scroll_up(Term *t, int top, int bot, int n) {
    if (top < 0) top = 0;
    if (bot >= t->rows) bot = t->rows - 1;
    if (top >= bot || n <= 0) return;
    Cell (*b)[MAX_COLS] = active_buf(t);
    if (n > bot - top + 1) n = bot - top + 1;
    for (int r = top; r <= bot - n; r++) {
        memcpy(b[r], b[r + n], sizeof(Cell) * (size_t)t->cols);
    }
    for (int r = bot - n + 1; r <= bot; r++) {
        clear_row(t, r, 0, t->cols);
    }
}

static void scroll_down(Term *t, int top, int bot, int n) {
    if (top < 0) top = 0;
    if (bot >= t->rows) bot = t->rows - 1;
    if (top >= bot || n <= 0) return;
    Cell (*b)[MAX_COLS] = active_buf(t);
    if (n > bot - top + 1) n = bot - top + 1;
    for (int r = bot; r >= top + n; r--) {
        memcpy(b[r], b[r - n], sizeof(Cell) * (size_t)t->cols);
    }
    for (int r = top; r < top + n; r++) {
        clear_row(t, r, 0, t->cols);
    }
}

static void term_init(Term *t, int cols, int rows) {
    memset(t, 0, sizeof(*t));
    t->cols = clamp_int(cols, 20, MAX_COLS);
    t->rows = clamp_int(rows, 5, MAX_ROWS);
    t->scroll_top = 0;
    t->scroll_bot = t->rows - 1;
    for (int r = 0; r < MAX_ROWS; r++) {
        for (int c = 0; c < MAX_COLS; c++) {
            t->main_buf[r][c].ch = ' ';
            t->alt_buf[r][c].ch = ' ';
        }
    }
    t->seq = 1;
}

static void term_resize(Term *t, int cols, int rows) {
    cols = clamp_int(cols, 20, MAX_COLS);
    rows = clamp_int(rows, 5, MAX_ROWS);
    t->cols = cols;
    t->rows = rows;
    t->scroll_top = 0;
    t->scroll_bot = rows - 1;
    t->cx = clamp_int(t->cx, 0, cols - 1);
    t->cy = clamp_int(t->cy, 0, rows - 1);
    t->saved_cx = clamp_int(t->saved_cx, 0, cols - 1);
    t->saved_cy = clamp_int(t->saved_cy, 0, rows - 1);
    t->main_cx = clamp_int(t->main_cx, 0, cols - 1);
    t->main_cy = clamp_int(t->main_cy, 0, rows - 1);
    if (g_pty_fd >= 0) {
        struct winsize ws;
        memset(&ws, 0, sizeof(ws));
        ws.ws_col = (unsigned short)cols;
        ws.ws_row = (unsigned short)rows;
        ioctl(g_pty_fd, TIOCSWINSZ, &ws);
    }
    t->seq++;
}

static void term_put_cp(Term *t, uint32_t cp) {
    if (cp == 0xFE0F || cp == 0x200D) return;
    if (cp < 0x20 || cp == 0x7F || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
        cp = 0xFFFD;
    }
    if (t->cx >= t->cols) {
        t->cx = 0;
        if (t->cy >= t->scroll_bot) {
            scroll_up(t, t->scroll_top, t->scroll_bot, 1);
        } else if (t->cy + 1 < t->rows) {
            t->cy++;
        }
    }
    t->cx = clamp_int(t->cx, 0, t->cols - 1);
    t->cy = clamp_int(t->cy, 0, t->rows - 1);
    Cell (*b)[MAX_COLS] = active_buf(t);
    Cell *cell = &b[t->cy][t->cx];
    cell->ch = cp;
    cell->fg = t->cur_fg;
    cell->bg = t->cur_bg;
    cell->bold = t->cur_bold;
    cell->rev = t->cur_rev;
    t->cx++;
}

static void term_newline(Term *t) {
    if (t->cy >= t->scroll_bot) {
        scroll_up(t, t->scroll_top, t->scroll_bot, 1);
    } else if (t->cy + 1 < t->rows) {
        t->cy++;
    }
}

static void handle_sgr(Term *t) {
    if (t->csi_nparam == 0) {
        t->cur_fg = 0; t->cur_bg = 0; t->cur_bold = 0; t->cur_rev = 0;
        return;
    }
    for (int i = 0; i < t->csi_nparam; i++) {
        int p = t->csi_params[i];
        if (p == 0) {
            t->cur_fg = 0; t->cur_bg = 0; t->cur_bold = 0; t->cur_rev = 0;
        } else if (p == 1) {
            t->cur_bold = 1;
        } else if (p == 22) {
            t->cur_bold = 0;
        } else if (p == 7) {
            t->cur_rev = 1;
        } else if (p == 27) {
            t->cur_rev = 0;
        } else if (p >= 30 && p <= 37) {
            t->cur_fg = 0x01000000u | ANSI16[(p - 30) + (t->cur_bold ? 8 : 0)];
        } else if (p == 39) {
            t->cur_fg = 0;
        } else if (p >= 90 && p <= 97) {
            t->cur_fg = 0x01000000u | ANSI16[(p - 90) + 8];
        } else if (p >= 40 && p <= 47) {
            t->cur_bg = 0x01000000u | ANSI16[p - 40];
        } else if (p == 49) {
            t->cur_bg = 0;
        } else if (p >= 100 && p <= 107) {
            t->cur_bg = 0x01000000u | ANSI16[(p - 100) + 8];
        } else if ((p == 38 || p == 48) && i + 1 < t->csi_nparam) {
            int is_fg = (p == 38);
            int mode = t->csi_params[i + 1];
            if (mode == 5 && i + 2 < t->csi_nparam) {
                uint32_t col = color256_to_rgb(t->csi_params[i + 2]);
                if (is_fg) t->cur_fg = col; else t->cur_bg = col;
                i += 2;
            } else if (mode == 2 && i + 4 < t->csi_nparam) {
                uint32_t r = (uint32_t)(t->csi_params[i + 2] & 0xFF);
                uint32_t g = (uint32_t)(t->csi_params[i + 3] & 0xFF);
                uint32_t b = (uint32_t)(t->csi_params[i + 4] & 0xFF);
                uint32_t col = 0x01000000u | (r << 16) | (g << 8) | b;
                if (is_fg) t->cur_fg = col; else t->cur_bg = col;
                i += 4;
            }
        }
    }
}

static int csi_p(Term *t, int idx, int defv) {
    if (idx < t->csi_nparam && t->csi_params[idx] > 0) return t->csi_params[idx];
    return defv;
}

static void handle_csi(Term *t, char cmd) {
    if (t->csi_has_cur && t->csi_nparam < MAX_CSI_P) {
        t->csi_params[t->csi_nparam++] = t->csi_cur;
    }

    if (t->csi_priv != 0) {
        if (t->csi_priv == '?') {
            for (int i = 0; i < t->csi_nparam; i++) {
                int p = t->csi_params[i];
                if (p == 1049 || p == 47 || p == 1047) {
                    if (cmd == 'h' && !t->in_alt) {
                        t->main_cx = clamp_int(t->cx, 0, t->cols - 1);
                        t->main_cy = clamp_int(t->cy, 0, t->rows - 1);
                        t->in_alt = 1;
                        clear_screen(t);
                        t->cx = 0; t->cy = 0;
                    } else if (cmd == 'l' && t->in_alt) {
                        t->in_alt = 0;
                        t->cx = clamp_int(t->main_cx, 0, t->cols - 1);
                        t->cy = clamp_int(t->main_cy, 0, t->rows - 1);
                    }
                }
            }
        }
        /* Ignore non-? private CSI prefixes (>, =, <) instead of falling through */
        return;
    }

    t->cx = clamp_int(t->cx, 0, t->cols - 1);
    t->cy = clamp_int(t->cy, 0, t->rows - 1);

    int n;
    switch (cmd) {
        case 'A': /* CUU */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS);
            t->cy = clamp_int(t->cy - n, 0, t->rows - 1);
            break;
        case 'B': /* CUD */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS);
            t->cy = clamp_int(t->cy + n, 0, t->rows - 1);
            break;
        case 'C': /* CUF */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_COLS);
            t->cx = clamp_int(t->cx + n, 0, t->cols - 1);
            break;
        case 'D': /* CUB */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_COLS);
            t->cx = clamp_int(t->cx - n, 0, t->cols - 1);
            break;
        case 'E': /* CNL */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS);
            t->cy = clamp_int(t->cy + n, 0, t->rows - 1);
            t->cx = 0;
            break;
        case 'F': /* CPL */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS);
            t->cy = clamp_int(t->cy - n, 0, t->rows - 1);
            t->cx = 0;
            break;
        case 'G': /* CHA */
            t->cx = clamp_int(csi_p(t, 0, 1) - 1, 0, t->cols - 1);
            break;
        case 'd': /* VPA */
            t->cy = clamp_int(csi_p(t, 0, 1) - 1, 0, t->rows - 1);
            break;
        case 'H':
        case 'f': /* CUP */
            t->cy = clamp_int(csi_p(t, 0, 1) - 1, 0, t->rows - 1);
            t->cx = clamp_int(csi_p(t, 1, 1) - 1, 0, t->cols - 1);
            break;
        case 'J': /* ED */
            n = (t->csi_nparam > 0) ? t->csi_params[0] : 0;
            if (n == 2 || n == 3) {
                clear_screen(t);
            } else if (n == 0) {
                clear_row(t, t->cy, t->cx, t->cols);
                for (int r = t->cy + 1; r < t->rows; r++) clear_row(t, r, 0, t->cols);
            } else if (n == 1) {
                for (int r = 0; r < t->cy; r++) clear_row(t, r, 0, t->cols);
                clear_row(t, t->cy, 0, t->cx + 1);
            }
            break;
        case 'K': /* EL */
            n = (t->csi_nparam > 0) ? t->csi_params[0] : 0;
            if (n == 0) clear_row(t, t->cy, t->cx, t->cols);
            else if (n == 1) clear_row(t, t->cy, 0, t->cx + 1);
            else if (n == 2) clear_row(t, t->cy, 0, t->cols);
            break;
        case 'L': /* IL */
            scroll_down(t, t->cy, t->scroll_bot, clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS));
            break;
        case 'M': /* DL */
            scroll_up(t, t->cy, t->scroll_bot, clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS));
            break;
        case 'P': { /* DCH */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_COLS);
            Cell (*b)[MAX_COLS] = active_buf(t);
            for (int c = t->cx; c < t->cols; c++) {
                b[t->cy][c] = (c + n < t->cols) ? b[t->cy][c + n] : blank_cell(t);
            }
            break;
        }
        case '@': { /* ICH */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_COLS);
            Cell (*b)[MAX_COLS] = active_buf(t);
            for (int c = t->cols - 1; c >= t->cx; c--) {
                b[t->cy][c] = (c - n >= t->cx) ? b[t->cy][c - n] : blank_cell(t);
            }
            break;
        }
        case 'X': /* ECH */
            n = clamp_int(csi_p(t, 0, 1), 1, MAX_COLS);
            clear_row(t, t->cy, t->cx, t->cx + n);
            break;
        case 'S': /* SU */
            scroll_up(t, t->scroll_top, t->scroll_bot, clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS));
            break;
        case 'T': /* SD */
            scroll_down(t, t->scroll_top, t->scroll_bot, clamp_int(csi_p(t, 0, 1), 1, MAX_ROWS));
            break;
        case 'r': /* DECSTBM */
            t->scroll_top = clamp_int(csi_p(t, 0, 1) - 1, 0, t->rows - 1);
            t->scroll_bot = clamp_int(csi_p(t, 1, t->rows) - 1, 0, t->rows - 1);
            if (t->scroll_top >= t->scroll_bot) {
                t->scroll_top = 0;
                t->scroll_bot = t->rows - 1;
            }
            t->cx = 0; t->cy = 0;
            break;
        case 's':
            t->saved_cx = clamp_int(t->cx, 0, t->cols - 1);
            t->saved_cy = clamp_int(t->cy, 0, t->rows - 1);
            break;
        case 'u':
            t->cx = clamp_int(t->saved_cx, 0, t->cols - 1);
            t->cy = clamp_int(t->saved_cy, 0, t->rows - 1);
            break;
        case 'm':
            handle_sgr(t);
            break;
        case 'n':
            if (t->csi_nparam > 0 && t->csi_params[0] == 6 && g_pty_fd >= 0) {
                char reply[32];
                int rlen = snprintf(reply, sizeof(reply), "\x1b[%d;%dR", t->cy + 1, t->cx + 1);
                if (rlen > 0) (void)write_pty_bounded(g_pty_fd, reply, (size_t)rlen, 50);
            }
            break;
        default:
            break;
    }
}

static void term_feed_byte(Term *t, unsigned char b) {
    if (t->state == 3) { /* OSC */
        if (b == 0x07) { t->state = 0; }
        else if (b == 0x1B) { t->state = 4; }
        return;
    }
    if (t->state == 4) { /* OSC_ESC */
        t->state = 0;
        return;
    }
    if (t->state == 5) { /* Charset designation ESC(X */
        t->state = 0;
        return;
    }
    if (t->state == 1) { /* ESC */
        if (b == '[') {
            t->state = 2;
            t->csi_priv = 0;
            t->csi_nparam = 0;
            t->csi_cur = 0;
            t->csi_has_cur = 0;
        } else if (b == ']') {
            t->state = 3;
        } else if (b == '(' || b == ')' || b == '*' || b == '+') {
            t->state = 5;
        } else if (b == 'M') { /* Reverse index */
            if (t->cy <= t->scroll_top) scroll_down(t, t->scroll_top, t->scroll_bot, 1);
            else if (t->cy > 0) t->cy--;
            t->state = 0;
        } else if (b == '7') {
            t->saved_cx = clamp_int(t->cx, 0, t->cols - 1);
            t->saved_cy = clamp_int(t->cy, 0, t->rows - 1);
            t->state = 0;
        } else if (b == '8') {
            t->cx = clamp_int(t->saved_cx, 0, t->cols - 1);
            t->cy = clamp_int(t->saved_cy, 0, t->rows - 1);
            t->state = 0;
        } else if (b == 'c') {
            clear_screen(t); t->cx = 0; t->cy = 0; t->state = 0;
        } else {
            t->state = 0;
        }
        return;
    }
    if (t->state == 2) { /* CSI */
        if (b >= '0' && b <= '9') {
            if (t->csi_cur < 65535) {
                t->csi_cur = t->csi_cur * 10 + (b - '0');
                if (t->csi_cur > 65535) t->csi_cur = 65535;
            }
            t->csi_has_cur = 1;
        } else if (b == ';') {
            if (t->csi_nparam < MAX_CSI_P) {
                t->csi_params[t->csi_nparam++] = t->csi_has_cur ? t->csi_cur : 0;
            }
            t->csi_cur = 0;
            t->csi_has_cur = 0;
        } else if (b == '?' || b == '>' || b == '=' || b == '<') {
            t->csi_priv = b;
        } else if (b >= 0x40 && b <= 0x7E) {
            handle_csi(t, (char)b);
            t->state = 0;
        } else if (b == 0x1B) {
            t->state = 1;
        }
        return;
    }

    /* Normal state */
    if (b == 0x1B) {
        t->state = 1;
        t->utf8_rem = 0;
        return;
    }
    if (b == '\r') { t->cx = 0; return; }
    if (b == '\n' || b == '\v' || b == '\f') { term_newline(t); return; }
    if (b == '\b') { if (t->cx > 0) t->cx--; return; }
    if (b == '\t') {
        int next = (t->cx + 8) & ~7;
        if (next >= t->cols) next = t->cols - 1;
        t->cx = next;
        return;
    }
    if (b < 0x20 || b == 0x7F) return;

    /* UTF-8 decoding with overlong / surrogate / out-of-range rejection */
    if (t->utf8_rem > 0) {
        if ((b & 0xC0) == 0x80) {
            t->utf8_cp = (t->utf8_cp << 6) | (b & 0x3F);
            t->utf8_rem--;
            if (t->utf8_rem == 0) {
                uint32_t cp = t->utf8_cp;
                if (cp < t->utf8_min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
                    cp = 0xFFFD;
                }
                term_put_cp(t, cp);
            }
            return;
        }
        t->utf8_rem = 0;
    }
    if (b < 0x80) {
        term_put_cp(t, b);
    } else if ((b & 0xE0) == 0xC0) {
        t->utf8_cp = b & 0x1F; t->utf8_min = 0x80; t->utf8_rem = 1;
    } else if ((b & 0xF0) == 0xE0) {
        t->utf8_cp = b & 0x0F; t->utf8_min = 0x800; t->utf8_rem = 2;
    } else if ((b & 0xF8) == 0xF0) {
        t->utf8_cp = b & 0x07; t->utf8_min = 0x10000; t->utf8_rem = 3;
    }
}

static void term_feed(Term *t, const unsigned char *buf, size_t len) {
    for (size_t i = 0; i < len; i++) term_feed_byte(t, buf[i]);
    t->seq++;
}

static void spawn_shell(void) {
    if (g_pty_fd >= 0) {
        close(g_pty_fd);
        g_pty_fd = -1;
    }
    if (g_child_pgid > 0) {
        kill(-g_child_pgid, SIGHUP);
        kill(-g_child_pgid, SIGKILL);
        g_child_pgid = -1;
    }
    if (g_child_pid > 0) {
        kill(g_child_pid, SIGKILL);
        int st = 0;
        while (waitpid(g_child_pid, &st, 0) < 0 && errno == EINTR) {}
        g_child_pid = -1;
    }
    g_child_alive = 0;

    term_init(&g_term, g_term.cols > 0 ? g_term.cols : DEF_COLS,
              g_term.rows > 0 ? g_term.rows : DEF_ROWS);

    struct winsize ws;
    memset(&ws, 0, sizeof(ws));
    ws.ws_col = (unsigned short)g_term.cols;
    ws.ws_row = (unsigned short)g_term.rows;

    int master = -1;
    pid_t pid = forkpty(&master, NULL, NULL, &ws);
    if (pid < 0) {
        const char *msg = "forkpty failed\r\n";
        term_feed(&g_term, (const unsigned char *)msg, strlen(msg));
        g_child_alive = 0;
        return;
    }

    if (pid == 0) {
        /* Restore default signals and close ALL inherited fds >= 3 (sfd, cfd, etc.) */
        signal(SIGPIPE, SIG_DFL);
        signal(SIGCHLD, SIG_DFL);
        close_fds_from(3);

        const char *home = "/rw_data/ioniqapp/home";
        if (mkdir(home, 0755) != 0 && errno != EEXIST) home = "/tmp";
        (void)chdir(home);

        setenv("HOME", home, 1);
        setenv("TERM", "xterm-256color", 1);
        setenv("COLORTERM", "truecolor", 1);
        setenv("LANG", "C.UTF-8", 1);
        setenv("LC_ALL", "C.UTF-8", 1);
        setenv("PS1", "\\[\\033[1;36m\\]ioniq6\\[\\033[0m\\]:\\[\\033[1;34m\\]\\w\\[\\033[0m\\]\\$ ", 1);
        setenv("PATH", "/rw_data/ioniqapp/bin:/rw_data/lan:/usr/sbin:/sbin:/usr/bin:/bin", 1);

        if (access("/bin/bash", X_OK) == 0) {
            execl("/bin/bash", "bash", "--noprofile", "--norc", "-i", (char *)NULL);
        }
        execl("/bin/sh", "sh", "-i", (char *)NULL);
        _exit(127);
    }

    g_pty_fd = master;
    set_cloexec(g_pty_fd);
    int fl = fcntl(g_pty_fd, F_GETFL, 0);
    if (fl >= 0) fcntl(g_pty_fd, F_SETFL, fl | O_NONBLOCK);
    g_child_pid = pid;
    g_child_pgid = pid;
    g_child_alive = 1;
}

static void drain_pty(void) {
    if (g_child_pid > 0) {
        int st = 0;
        pid_t w = waitpid(g_child_pid, &st, WNOHANG);
        if (w == g_child_pid) {
            g_child_pid = -1;
            if (g_child_alive) {
                g_child_alive = 0;
            }
        }
    }
    if (g_pty_fd < 0) return;

    unsigned char buf[8192];
    for (int iter = 0; iter < 32; iter++) {
        ssize_t n = read(g_pty_fd, buf, sizeof(buf));
        if (n > 0) {
            term_feed(&g_term, buf, (size_t)n);
        } else if (n == 0) {
            int was_alive = g_child_alive;
            g_child_alive = 0;
            close(g_pty_fd);
            g_pty_fd = -1;
            if (was_alive) {
                const char *ex = "\r\n[shell exited — tap Reset to restart]\r\n";
                term_feed(&g_term, (const unsigned char *)ex, strlen(ex));
            }
            break;
        } else {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) break;
            int was_alive = g_child_alive;
            g_child_alive = 0;
            close(g_pty_fd);
            g_pty_fd = -1;
            if (was_alive && errno == EIO) {
                const char *ex = "\r\n[shell exited — tap Reset to restart]\r\n";
                term_feed(&g_term, (const unsigned char *)ex, strlen(ex));
            }
            break;
        }
    }
    if (g_child_pid > 0) {
        int st = 0;
        pid_t w = waitpid(g_child_pid, &st, WNOHANG);
        if (w == g_child_pid) {
            g_child_pid = -1;
            g_child_alive = 0;
        }
    }
}

typedef struct {
    char *data;
    size_t len;
    size_t cap;
    int err;
} SB;

static void sb_init(SB *s, size_t cap) {
    s->data = malloc(cap);
    s->len = 0;
    s->cap = s->data ? cap : 0;
    s->err = s->data ? 0 : 1;
    if (s->data) s->data[0] = '\0';
}

static void sb_append(SB *s, const char *str, size_t n) {
    if (s->err || !s->data) { s->err = 1; return; }
    if (s->len + n + 1 > s->cap) {
        size_t ncap = s->cap * 2 + n + 1024;
        char *nd = realloc(s->data, ncap);
        if (!nd) { s->err = 1; return; }
        s->data = nd;
        s->cap = ncap;
    }
    memcpy(s->data + s->len, str, n);
    s->len += n;
    s->data[s->len] = '\0';
}

static void sb_puts(SB *s, const char *str) {
    sb_append(s, str, strlen(str));
}

static void sb_put_utf8_html_json(SB *s, uint32_t cp) {
    if (cp < 0x20 || cp == 0x7F || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
        cp = '?';
    }
    if (cp == '<') { sb_puts(s, "&lt;"); return; }
    if (cp == '>') { sb_puts(s, "&gt;"); return; }
    if (cp == '&') { sb_puts(s, "&amp;"); return; }
    if (cp == '"') { sb_puts(s, "\\\""); return; }
    if (cp == '\\') { sb_puts(s, "\\\\"); return; }
    if (cp == ' ') { sb_puts(s, "&nbsp;"); return; }
    char u[4];
    size_t n = 0;
    if (cp < 0x80) {
        u[0] = (char)cp; n = 1;
    } else if (cp < 0x800) {
        u[0] = (char)(0xC0 | (cp >> 6));
        u[1] = (char)(0x80 | (cp & 0x3F));
        n = 2;
    } else if (cp < 0x10000) {
        u[0] = (char)(0xE0 | (cp >> 12));
        u[1] = (char)(0x80 | ((cp >> 6) & 0x3F));
        u[2] = (char)(0x80 | (cp & 0x3F));
        n = 3;
    } else {
        u[0] = (char)(0xF0 | (cp >> 18));
        u[1] = (char)(0x80 | ((cp >> 12) & 0x3F));
        u[2] = (char)(0x80 | ((cp >> 6) & 0x3F));
        u[3] = (char)(0x80 | (cp & 0x3F));
        n = 4;
    }
    sb_append(s, u, n);
}

static void render_screen_json(Term *t, SB *out) {
    char hdr[256];
    snprintf(hdr, sizeof(hdr),
        "{\"ok\":true,\"changed\":true,\"seq\":%lu,\"cols\":%d,\"rows\":%d,"
        "\"cx\":%d,\"cy\":%d,\"alive\":%s,\"alt\":%s,\"html\":\"",
        t->seq, t->cols, t->rows, t->cx, t->cy,
        g_child_alive ? "true" : "false",
        t->in_alt ? "true" : "false");
    sb_puts(out, hdr);

    Cell (*b)[MAX_COLS] = active_buf(t);
    for (int r = 0; r < t->rows; r++) {
        int last = -1;
        for (int c = t->cols - 1; c >= 0; c--) {
            if (b[r][c].ch != ' ' || b[r][c].bg != 0 || b[r][c].rev || (r == t->cy && c == t->cx)) {
                last = c;
                break;
            }
        }
        int span_open = 0;
        uint32_t cur_fg = 0, cur_bg = 0;
        int cur_bold = 0;

        for (int c = 0; c <= last; c++) {
            Cell cell = b[r][c];
            uint32_t fg = cell.fg;
            uint32_t bg = cell.bg;
            int bold = cell.bold;
            if (cell.rev) {
                uint32_t tmp = fg ? fg : 0x01E2E8F0u;
                fg = bg ? bg : 0x010D131Au;
                bg = tmp;
            }
            if (r == t->cy && c == t->cx && g_child_alive) {
                fg = 0x010B1118u;
                bg = 0x0100A4E4u;
            }

            if (fg != cur_fg || bg != cur_bg || bold != cur_bold) {
                if (span_open) {
                    sb_puts(out, "</span>");
                    span_open = 0;
                }
                if (fg || bg || bold) {
                    char style[160];
                    int sl = snprintf(style, sizeof(style), "<span style=\\\"");
                    if (fg) sl += snprintf(style + sl, sizeof(style) - (size_t)sl, "color:#%06x;", fg & 0xFFFFFFu);
                    if (bg) sl += snprintf(style + sl, sizeof(style) - (size_t)sl, "background-color:#%06x;", bg & 0xFFFFFFu);
                    if (bold) sl += snprintf(style + sl, sizeof(style) - (size_t)sl, "font-weight:bold;");
                    snprintf(style + sl, sizeof(style) - (size_t)sl, "\\\">");
                    sb_puts(out, style);
                    span_open = 1;
                }
                cur_fg = fg; cur_bg = bg; cur_bold = bold;
            }
            sb_put_utf8_html_json(out, cell.ch ? cell.ch : ' ');
        }
        if (span_open) sb_puts(out, "</span>");
        if (r + 1 < t->rows) sb_puts(out, "<br>");
    }
    sb_puts(out, "\"}");
}

static int hex_val(int c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static size_t url_decode_raw(const char *src, size_t slen, char *dst, size_t cap) {
    size_t i = 0, o = 0;
    while (i < slen && o + 1 < cap) {
        if (src[i] == '%' && i + 2 < slen) {
            int hi = hex_val((unsigned char)src[i + 1]);
            int lo = hex_val((unsigned char)src[i + 2]);
            if (hi >= 0 && lo >= 0) {
                dst[o++] = (char)((hi << 4) | lo);
                i += 3;
                continue;
            }
        } else if (src[i] == '+') {
            dst[o++] = ' ';
            i++;
            continue;
        }
        dst[o++] = src[i++];
    }
    dst[o] = '\0';
    return o;
}

static int get_param_raw(const char *qs, const char *key, char *out, size_t cap, size_t *out_len) {
    size_t klen = strlen(key);
    const char *p = qs;
    out[0] = '\0';
    if (out_len) *out_len = 0;
    if (!qs || !*qs) return 0;
    while (*p) {
        const char *amp = strchr(p, '&');
        size_t plen = amp ? (size_t)(amp - p) : strlen(p);
        const char *eq = memchr(p, '=', plen);
        if (eq && (size_t)(eq - p) == klen && memcmp(p, key, klen) == 0) {
            size_t n = url_decode_raw(eq + 1, plen - klen - 1, out, cap);
            if (out_len) *out_len = n;
            return 1;
        }
        if (!amp) break;
        p = amp + 1;
    }
    return 0;
}

static void send_all(int fd, const char *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            break;
        }
        off += (size_t)n;
    }
}

static void send_json(int fd, int code, const char *txt, const char *body, size_t blen) {
    char hdr[512];
    int hl = snprintf(hdr, sizeof(hdr),
        "HTTP/1.0 %d %s\r\n"
        "Content-Type: application/json; charset=utf-8\r\n"
        "Content-Length: %zu\r\n"
        "Cache-Control: no-store\r\n"
        "Connection: close\r\n\r\n",
        code, txt, blen);
    if (hl > 0) send_all(fd, hdr, (size_t)hl);
    send_all(fd, body, blen);
}

static void finish_client_socket(int cfd) {
    shutdown(cfd, SHUT_WR);
    struct pollfd pfd = { cfd, POLLIN, 0 };
    char drain[256];
    int64_t end_ms = monotonic_ms() + 50;
    for (;;) {
        int64_t rem = end_ms - monotonic_ms();
        if (rem <= 0) break;
        if (poll(&pfd, 1, (int)rem) <= 0) break;
        if (read(cfd, drain, sizeof(drain)) <= 0) break;
    }
    close(cfd);
}

static int read_http_request(int cfd, char *req, size_t req_cap,
                             size_t *hdr_end_out, long *clen_out, int *has_origin_out) {
    size_t rlen = 0, hdr_end = 0;
    long clen = 0;
    int has_origin = 0;
    int64_t deadline = monotonic_ms() + 2000;

    while (rlen + 1 < req_cap) {
        int64_t rem = deadline - monotonic_ms();
        if (rem <= 0) return 408;

        struct pollfd pfd = { cfd, POLLIN, 0 };
        int rc = poll(&pfd, 1, (int)rem);
        if (rc < 0) {
            if (errno == EINTR) continue;
            return 400;
        }
        if (rc == 0) return 408;

        ssize_t n = read(cfd, req + rlen, req_cap - 1 - rlen);
        if (n < 0) {
            if (errno == EINTR) continue;
            return 400;
        }
        if (n == 0) break;
        rlen += (size_t)n;
        req[rlen] = '\0';

        if (!hdr_end) {
            char *sep = memmem(req, rlen, "\r\n\r\n", 4);
            if (sep) {
                hdr_end = (size_t)(sep - req) + 4;
                const char *p = req;
                while (p < sep) {
                    const char *nl = memchr(p, '\n', (size_t)(sep - p));
                    size_t line_len = nl ? (size_t)(nl - p) : (size_t)(sep - p);
                    if (line_len >= 15 && strncasecmp(p, "Content-Length:", 15) == 0) {
                        const char *v = p + 15;
                        while (v < p + line_len && (*v == ' ' || *v == '\t')) v++;
                        if (v >= p + line_len || !isdigit((unsigned char)*v)) return 400;
                        char *ep = NULL;
                        errno = 0;
                        long parsed = strtol(v, &ep, 10);
                        if (errno != 0 || parsed < 0 || parsed > (long)(req_cap - 1)) return 413;
                        while (ep < p + line_len && (*ep == ' ' || *ep == '\t' || *ep == '\r')) ep++;
                        if (ep != p + line_len) return 400;
                        clen = parsed;
                    } else if (line_len >= 7 && strncasecmp(p, "Origin:", 7) == 0) {
                        has_origin = 1;
                    }
                    if (!nl) break;
                    p = nl + 1;
                }
                if ((size_t)clen > req_cap - 1 - hdr_end) return 413;
            }
        }
        if (hdr_end && (long)(rlen - hdr_end) >= clen) break;
    }

    if (rlen == 0) return -1;
    if (!hdr_end) return 400;
    if ((long)(rlen - hdr_end) < clen) return 408;

    req[hdr_end + (size_t)clen] = '\0';
    *hdr_end_out = hdr_end;
    *clen_out = clen;
    *has_origin_out = has_origin;
    return 0;
}

static void handle_http(int cfd) {
    char req[8192];
    size_t hdr_end = 0;
    long clen = 0;
    int has_origin = 0;

    int rrc = read_http_request(cfd, req, sizeof(req), &hdr_end, &clen, &has_origin);
    if (rrc < 0) return;
    if (rrc == 408) {
        const char *m = "{\"ok\":false,\"error\":\"request_timeout\"}";
        send_json(cfd, 408, "Request Timeout", m, strlen(m));
        return;
    }
    if (rrc == 413) {
        const char *m = "{\"ok\":false,\"error\":\"payload_too_large\"}";
        send_json(cfd, 413, "Payload Too Large", m, strlen(m));
        return;
    }
    if (rrc != 0) {
        const char *m = "{\"ok\":false,\"error\":\"bad_request\"}";
        send_json(cfd, 400, "Bad Request", m, strlen(m));
        return;
    }
    if (has_origin) {
        const char *m = "{\"ok\":false,\"error\":\"origin_forbidden\"}";
        send_json(cfd, 403, "Forbidden", m, strlen(m));
        return;
    }

    char method[16] = {0}, raw_path[512] = {0};
    if (sscanf(req, "%15s %511s", method, raw_path) != 2) {
        const char *m = "{\"ok\":false,\"error\":\"bad_request\"}";
        send_json(cfd, 400, "Bad Request", m, strlen(m));
        return;
    }

    char path[512], query[512] = {0};
    char *qm = strchr(raw_path, '?');
    if (qm) {
        size_t pl = (size_t)(qm - raw_path);
        if (pl >= sizeof(path)) pl = sizeof(path) - 1;
        memcpy(path, raw_path, pl); path[pl] = '\0';
        snprintf(query, sizeof(query), "%s", qm + 1);
    } else {
        snprintf(path, sizeof(path), "%s", raw_path);
    }

    int is_get = (strcmp(method, "GET") == 0);
    int is_post = (strcmp(method, "POST") == 0);
    const char *body = req + hdr_end;

    drain_pty();

    if (strcmp(path, "/health") == 0) {
        if (!is_get) {
            const char *m = "{\"ok\":false,\"error\":\"method_not_allowed\"}";
            send_json(cfd, 405, "Method Not Allowed", m, strlen(m));
            return;
        }
        char buf[160];
        int n = snprintf(buf, sizeof(buf),
            "{\"ok\":true,\"service\":\"ioniqtermd\",\"alive\":%s,\"cols\":%d,\"rows\":%d}",
            g_child_alive ? "true" : "false", g_term.cols, g_term.rows);
        send_json(cfd, 200, "OK", buf, (size_t)n);
    } else if (strcmp(path, "/api/term/screen") == 0) {
        if (!is_get) {
            const char *m = "{\"ok\":false,\"error\":\"method_not_allowed\"}";
            send_json(cfd, 405, "Method Not Allowed", m, strlen(m));
            return;
        }
        char since_s[32];
        unsigned long since = 0;
        if (get_param_raw(query, "since", since_s, sizeof(since_s), NULL)) {
            since = strtoul(since_s, NULL, 10);
        }
        if (since > 0 && since == g_term.seq) {
            char buf[128];
            int n = snprintf(buf, sizeof(buf),
                "{\"ok\":true,\"changed\":false,\"seq\":%lu,\"alive\":%s}",
                g_term.seq, g_child_alive ? "true" : "false");
            send_json(cfd, 200, "OK", buf, (size_t)n);
        } else {
            SB sb;
            sb_init(&sb, 16384);
            render_screen_json(&g_term, &sb);
            if (sb.err || !sb.data) {
                const char *m = "{\"ok\":false,\"error\":\"oom\"}";
                send_json(cfd, 500, "Internal Server Error", m, strlen(m));
            } else {
                send_json(cfd, 200, "OK", sb.data, sb.len);
            }
            free(sb.data);
        }
    } else if (strcmp(path, "/api/term/input") == 0) {
        if (!is_post) {
            const char *m = "{\"ok\":false,\"error\":\"method_not_allowed\"}";
            send_json(cfd, 405, "Method Not Allowed", m, strlen(m));
            return;
        }
        char data[2048];
        size_t dlen = 0;
        int write_err = 0;
        if (get_param_raw(body, "data", data, sizeof(data), &dlen) && dlen > 0) {
            if (!g_child_alive || g_pty_fd < 0) spawn_shell();
            if (g_pty_fd >= 0) {
                if (write_pty_bounded(g_pty_fd, data, dlen, 200) != 0) {
                    write_err = 1;
                } else {
                    struct timespec ts = { 0, 20000000 };
                    nanosleep(&ts, NULL);
                    drain_pty();
                }
            }
        }
        if (write_err) {
            const char *m = "{\"ok\":false,\"error\":\"pty_write_failed\"}";
            send_json(cfd, 503, "Service Unavailable", m, strlen(m));
        } else {
            char buf[96];
            int n = snprintf(buf, sizeof(buf), "{\"ok\":true,\"seq\":%lu}", g_term.seq);
            send_json(cfd, 200, "OK", buf, (size_t)n);
        }
    } else if (strcmp(path, "/api/term/resize") == 0) {
        if (!is_post) {
            const char *m = "{\"ok\":false,\"error\":\"method_not_allowed\"}";
            send_json(cfd, 405, "Method Not Allowed", m, strlen(m));
            return;
        }
        char cs[16], rs[16];
        int cols = g_term.cols, rows = g_term.rows;
        if (get_param_raw(body, "cols", cs, sizeof(cs), NULL)) cols = atoi(cs);
        if (get_param_raw(body, "rows", rs, sizeof(rs), NULL)) rows = atoi(rs);
        term_resize(&g_term, cols, rows);
        char buf[128];
        int n = snprintf(buf, sizeof(buf),
            "{\"ok\":true,\"cols\":%d,\"rows\":%d,\"seq\":%lu}",
            g_term.cols, g_term.rows, g_term.seq);
        send_json(cfd, 200, "OK", buf, (size_t)n);
    } else if (strcmp(path, "/api/term/reset") == 0) {
        if (!is_post) {
            const char *m = "{\"ok\":false,\"error\":\"method_not_allowed\"}";
            send_json(cfd, 405, "Method Not Allowed", m, strlen(m));
            return;
        }
        spawn_shell();
        struct timespec ts = { 0, 80000000 };
        nanosleep(&ts, NULL);
        drain_pty();
        char buf[96];
        int n = snprintf(buf, sizeof(buf), "{\"ok\":true,\"seq\":%lu}", g_term.seq);
        send_json(cfd, 200, "OK", buf, (size_t)n);
    } else {
        const char *nf = "{\"ok\":false,\"error\":\"not_found\"}";
        send_json(cfd, 404, "Not Found", nf, strlen(nf));
    }
}

int main(int argc, char **argv) {
    int port = DEFAULT_PORT;
    for (int i = 1; i < argc; i++) {
        if ((strcmp(argv[i], "-p") == 0 || strcmp(argv[i], "--port") == 0) && i + 1 < argc) {
            port = atoi(argv[++i]);
        }
    }

    signal(SIGPIPE, SIG_IGN);
    term_init(&g_term, DEF_COLS, DEF_ROWS);

    int sfd = socket(AF_INET, SOCK_STREAM, 0);
    if (sfd < 0) { perror("socket"); return 1; }
    set_cloexec(sfd);
    int yes = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    addr.sin_addr.s_addr = htonl(0x7f000001u);

    if (bind(sfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("bind"); close(sfd); return 1;
    }
    if (listen(sfd, 16) < 0) {
        perror("listen"); close(sfd); return 1;
    }

    spawn_shell();

    fprintf(stderr, "ioniqtermd listening on 127.0.0.1:%d (%dx%d)\n",
            port, g_term.cols, g_term.rows);
    fflush(stderr);

    for (;;) {
        fd_set rfds;
        FD_ZERO(&rfds);
        FD_SET(sfd, &rfds);
        int maxfd = sfd;
        if (g_pty_fd >= 0 && g_child_alive) {
            FD_SET(g_pty_fd, &rfds);
            if (g_pty_fd > maxfd) maxfd = g_pty_fd;
        }
        struct timeval tv = { 0, 100000 };
        int rc = select(maxfd + 1, &rfds, NULL, NULL, &tv);
        if (rc < 0) {
            continue;
        }
        if (g_pty_fd >= 0 && g_child_alive && FD_ISSET(g_pty_fd, &rfds)) {
            drain_pty();
        }
        if (FD_ISSET(sfd, &rfds)) {
            int cfd = accept(sfd, NULL, NULL);
            if (cfd >= 0) {
                set_cloexec(cfd);
                handle_http(cfd);
                finish_client_socket(cfd);
            }
        }
    }
    return 0;
}
