/* What Apple's bash source expects from macOS and glibc lacks. build.sh
 * includes it before every source file of bash (gcc -include). */
#ifndef CCD2_COMPAT_H
#define CCD2_COMPAT_H

/* "Bad CPU type in executable"; Linux never returns it (macOS's value) */
#ifndef EBADEXEC
#define EBADEXEC 85
#endif

/* BSD libc: returns the format if it matches the default. Needs a prototype:
 * undeclared, its result would be cut to an int and bash would crash. */
static inline const char *
fmtcheck (const char *format, const char *fallback)
{
  return format ? format : fallback;
}

#endif
