// SPDX-License-Identifier: GPL-2.0-only
/* opflags: turn on (or off) the Google Play services settings that let Quick Share use Mosey.
 *   opflags db-on DB | db-off DB | db-show DB      phenotype.db; Play services must not be running
 *   opflags pb-nearby IN OUT | pb-core IN OUT      its stored settings (.pb), entries are field 5
 *   opflags pb-nearby-off IN OUT | pb-core-off IN OUT   take only our changes out again
 * The settings' names were found by the s23-ultra-tweaks project (Ashraf12Nas for the broadcast list). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "sqlite3.h"
#define NEARBY "com.google.android.gms.nearby"
#define CORE "com.google.android.gms"
#define BROADCAST_LIST "45645310"
static const char *nearby_flags[] = {
	"45704091", "45723015", "sharing_package_whitelist_check_bypass"
};
static const char *allowed_actions[] = {
	"com.ifpdos.systembar.action.HIDE_BAR",
	"com.seewo.freeform.TASK_MOVE_NO_RESIZE",
	NEARBY ".sharing.TRANSFER_UPDATE", NEARBY ".sharing.TRANSFER_METADATA",
	NEARBY ".sharing.TRANSFER_FINISHED"
};
typedef unsigned char u8;
typedef unsigned long long u64;
static void die(const char *m)
{
	fprintf(stderr, "opflags: %s\n", m);
	exit(1);
}
static u64 read_varint(const u8 *b, size_t n, size_t *i)
{
	u64 r = 0;
	for (int s = 0; s < 64; s += 7) {
		if (*i >= n)
			die("cut-off file");
		u8 c = b[(*i)++];
		r |= (u64)(c & 127) << s;
		if (c < 128)
			return r;
	}
	die("bad number");
	return 0;
}
static size_t write_varint(u8 *o, u64 v)
{
	size_t k = 0;
	do {
		o[k] = v & 127;
		v >>= 7;
		if (v)
			o[k] |= 128;
		k++;
	} while (v);
	return k;
}
static size_t write_bytes(u8 *o, int f, const void *s, size_t n)
{
	size_t k = write_varint(o, f << 3 | 2);
	k += write_varint(o + k, n);
	memcpy(o + k, s, n);
	return k + n;
}
/* one field at *i: returns its number, moves *i past it; p/l = contents when it holds bytes, else p = 0 */
static int next_field(const u8 *b, size_t n, size_t *i, const u8 **p, size_t *l)
{
	u64 k = read_varint(b, n, i), v;
	*p = 0;
	*l = 0;
	switch (k & 7) {
	case 0:
		read_varint(b, n, i);
		break;
	case 1:
		*i += 8;
		break;
	case 5:
		*i += 4;
		break;
	case 2:
		v = read_varint(b, n, i);
		if (v > n - *i)
			die("cut-off entry");
		*p = b + *i;
		*l = v;
		*i += v;
		break;
	default:
		die("not a settings file");
	}
	if (*i > n)
		die("cut-off file");
	return k >> 3;
}
static u8 list[4096];
static size_t list_len;
static void list_add(const void *s, size_t n)
{
	const u8 *p;
	size_t i = 0, l;
	while (i < list_len) {
		next_field(list, list_len, &i, &p, &l);
		if (p && l == n && !memcmp(p, s, n))
			return;
	}
	if (list_len + n + 8 > sizeof list)
		die("list too long");
	list_len += write_bytes(list + list_len, 1, s, n);
}
static void list_merge(const u8 *b, size_t n, int off);
static int is_our_action(const u8 *p, size_t l)
{
	for (int k = 2; k < 5; k++)
		if (l == strlen(allowed_actions[k]) &&
		    !memcmp(p, allowed_actions[k], l))
			return 1;
	return 0;
}
/* our three, plus Play services' two defaults when it has no list of its own */
static void list_complete(void)
{
	for (int k = list_len ? 2 : 0; k < 5; k++)
		list_add(allowed_actions[k], strlen(allowed_actions[k]));
}
static void list_merge(const u8 *b, size_t n, int off)
{
	size_t i = 0, l;
	const u8 *p;
	while (i < n)
		if (next_field(b, n, &i, &p, &l) == 1 && p &&
		    !(off && is_our_action(p, l)))
			list_add(p, l);
}
static int is_number(const u8 *s, size_t l)
{
	if (!l)
		return 0;
	while (l--)
		if (*s < '0' || *s++ > '9')
			return 0;
	return 1;
}
/* does name a (a file entry) come after our name w? numbers first, by value; then text */
static int sorts_after(const u8 *a, size_t al, const char *w)
{
	size_t wl = strlen(w);
	int na = is_number(a, al), nw = is_number((const u8 *)w, wl);
	if (na != nw)
		return nw;
	if (na && al != wl)
		return al > wl;
	int c = memcmp(a, w, al < wl ? al : wl);
	return c ? c > 0 : al > wl;
}
static u8 *read_file(const char *f, size_t *n)
{
	FILE *h = fopen(f, "rb");
	if (!h) {
		perror(f);
		exit(1);
	}
	fseek(h, 0, SEEK_END);
	*n = ftell(h);
	rewind(h);
	u8 *b = malloc(*n + 1);
	if (!b || fread(b, 1, *n, h) != *n)
		die("read");
	fclose(h);
	return b;
}
static void edit_settings_file(const char *in, const char *out, int core,
			       int off)
{
	size_t n, l, nl;
	u8 *b = read_file(in, &n);
	const u8 *p, *q, *nm;
	int cnt = core ? 1 : 3;
	if (n < 1000)
		die("settings file too small");
	if (core)
		for (size_t i = 0; i < n;)
			if (next_field(b, n, &i, &p, &l) == 5 && p) {
				const u8 *v = 0;
				size_t vl = 0, j = 0, x;
				nm = 0;
				nl = 0;
				while (j < l) {
					int f = next_field(p, l, &j, &q, &x);
					if (f == 1)
						nm = q, nl = x;
					if (f == 6)
						v = q, vl = x;
				}
				if (nm && nl == 8 &&
				    !memcmp(nm, BROADCAST_LIST, 8) && v)
					list_merge(v, vl, off);
			}
	if (!off)
		list_complete();
	for (int k = 0; k < cnt; k++) {
		const char *w = core ? BROADCAST_LIST : nearby_flags[k];
		u8 e[5000], h[16], *o = malloc(n + 5100);
		size_t el, hl, ol = 0;
		int put = 0;
		el = write_bytes(e, 1, w, strlen(w));
		if (core)
			el += write_bytes(e + el, 6, list, list_len);
		else {
			e[el++] = 0x18;
			e[el++] = 1;
		}
		hl = 0;
		h[hl++] = 5 << 3 | 2;
		hl += write_varint(h + hl, el);
		if (off && !(core && list_len))
			put = 1; /* nothing to put back */
#define PUT_ENTRY                                                              \
	do {                                                                   \
		memcpy(o + ol, h, hl);                                         \
		ol += hl;                                                      \
		memcpy(o + ol, e, el);                                         \
		ol += el;                                                      \
		put = 1;                                                       \
	} while (0)
		int have = 0; /* is it in the file already? */
		for (size_t i = 0; i < n;)
			if (next_field(b, n, &i, &p, &l) == 5 && p) {
				size_t j = 0, x;
				while (j < l)
					if (next_field(p, l, &j, &q, &x) == 1 &&
					    x == strlen(w) && !memcmp(q, w, x))
						have = 1;
			}
		for (size_t i = 0, st; i < n;) {
			st = i;
			if (next_field(b, n, &i, &p, &l) == 5 && p) {
				size_t j = 0, x;
				nm = 0;
				nl = 0;
				while (j < l)
					if (next_field(p, l, &j, &q, &x) == 1)
						nm = q, nl = x;
				if (nm && nl == strlen(w) &&
				    !memcmp(nm, w, nl)) {
					if (!put)
						PUT_ENTRY;
					continue;
				} /* replace it where it is */
				if (nm && !put && !have &&
				    sorts_after(nm, nl, w))
					PUT_ENTRY;
			}
			memcpy(o + ol, b + st, i - st);
			ol += i - st;
		}
		if (!put)
			PUT_ENTRY;
		free(b);
		b = o;
		n = ol;
	}
	FILE *h = fopen(out, "wb");
	if (!h || fwrite(b, 1, n, h) != n || fclose(h))
		die("write");
}
static int print_row(void *u, int c, char **v, char **k)
{
	(void)u;
	(void)k;
	for (int i = 0; i < c; i++)
		printf("%s%s", i ? " " : "", v[i] ? v[i] : "-");
	puts("");
	return 0;
}
static sqlite3 *db;
static void sql(const char *s)
{
	char *e = 0;
	if (sqlite3_exec(db, s, print_row, 0, &e)) {
		fprintf(stderr, "opflags: %s\n", e);
		sqlite3_exec(db, "rollback", 0, 0, 0);
		exit(1);
	}
}
static long sql_number(const char *s)
{
	sqlite3_stmt *t;
	long r = -1;
	if (sqlite3_prepare_v2(db, s, -1, &t, 0))
		die(sqlite3_errmsg(db));
	if (sqlite3_step(t) == SQLITE_ROW)
		r = sqlite3_column_int64(t, 0);
	sqlite3_finalize(t);
	return r;
}
#define OUR_ROWS                                                                                                                                                                     \
	"account_id=0 and ((config_package_id=%ld and name in ('45704091','45723015','sharing_package_whitelist_check_bypass')) or (config_package_id=%ld and name='" BROADCAST_LIST \
	"'))"
int main(int c, char **a)
{
	if (c == 4 && !strcmp(a[1], "pb-nearby"))
		return edit_settings_file(a[2], a[3], 0, 0), 0;
	if (c == 4 && !strcmp(a[1], "pb-core"))
		return edit_settings_file(a[2], a[3], 1, 0), 0;
	if (c == 4 && !strcmp(a[1], "pb-nearby-off"))
		return edit_settings_file(a[2], a[3], 0, 1), 0;
	if (c == 4 && !strcmp(a[1], "pb-core-off"))
		return edit_settings_file(a[2], a[3], 1, 1), 0;
	if (c != 3 || strncmp(a[1], "db-", 3))
		die("usage: opflags db-on|db-off|db-show DB, pb-nearby[-off]|pb-core[-off] IN OUT");
	if (sqlite3_open_v2(a[2], &db, SQLITE_OPEN_READWRITE, 0))
		die(sqlite3_errmsg(db));
	sqlite3_busy_timeout(db, 5000);
	long nid = sql_number(
		     "select config_package_id from config_packages where name='" NEARBY
		     "'"),
	     cid = sql_number(
		     "select config_package_id from config_packages where name='" CORE
		     "'");
	char s[3000];
	if (nid < 0 || cid < 0)
		die("Play services has no Quick Share settings yet");
	if (strcmp(a[1], "db-show")) {
		int on = !strcmp(a[1], "db-on");
		if (!on && strcmp(a[1], "db-off"))
			die("unknown command");
		sql("begin immediate");
		snprintf(
			s, sizeof s,
			"delete from experiment_states_to_overrides where override_id in (select override_id from flag_overrides where " OUR_ROWS
			"); delete from flag_overrides where " OUR_ROWS,
			nid, cid, nid, cid);
		sql(s);
		if (on) {
			for (int k = 0; k < 3; k++) {
				snprintf(
					s, sizeof s,
					"insert into flag_overrides(config_package_id,account_id,name,value,type,source) values(%ld,0,'%s',1,2,0)",
					nid, nearby_flags[k]);
				sql(s);
			}
			list_complete();
			sqlite3_stmt *t;
			snprintf(
				s, sizeof s,
				"insert into flag_overrides(config_package_id,account_id,name,value,type,source) values(%ld,0,'" BROADCAST_LIST
				"',?,5,0)",
				cid);
			if (sqlite3_prepare_v2(db, s, -1, &t, 0) ||
			    sqlite3_bind_blob(t, 1, list, list_len,
					      SQLITE_STATIC) ||
			    sqlite3_step(t) != SQLITE_DONE)
				die(sqlite3_errmsg(db));
			sqlite3_finalize(t);
			snprintf(
				s, sizeof s,
				"insert or ignore into experiment_states_to_overrides(experiment_state_id,override_id) select s.experiment_state_id,o.override_id from experiment_states s join flag_overrides o on s.config_package_id=o.config_package_id where o.account_id=0 and o.config_package_id in (%ld,%ld) and o.name in ('45704091','45723015','sharing_package_whitelist_check_bypass','" BROADCAST_LIST
				"')",
				nid, cid);
			sql(s);
		}
		sql("commit");
	}
	sql("pragma wal_checkpoint(truncate)");
	sql("select 'check',quick_check from pragma_quick_check");
	snprintf(
		s, sizeof s,
		"select 'override',name,typeof(value),length(value),type,(select count(*) from experiment_states_to_overrides e where e.override_id=f.override_id) from flag_overrides f where " OUR_ROWS
		" order by name",
		nid, cid);
	sql(s);
	sql("select 'all overrides',count(*) from flag_overrides");
	sql("select 'links',count(*) from experiment_states_to_overrides");
	sqlite3_close(db);
	return 0;
}
