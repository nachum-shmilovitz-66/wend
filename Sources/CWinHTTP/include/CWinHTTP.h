// CWinHTTP: one blocking HTTPS GET over WinHTTP, for the update check.
//
// WinHTTP rather than Foundation's URLSession, which on Windows would pull FoundationNetworking
// and libcurl into the package. Behind C because it is a chain of handles that all have to be
// closed on every path, and its constants are macros the Swift importer drops.

#ifndef CWINHTTP_H
#define CWINHTTP_H

#include <stddef.h>
#include <wchar.h>

#ifdef __cplusplus
extern "C" {
#endif

/// GET https://<host><path>. Blocks for as long as the network takes, so never call it on the
/// message-loop thread, which owns the keyboard hook.
///
/// Returns 0 when an HTTP answer arrived, whatever its status: `*status` is the HTTP status and
/// `*body` / `*length` the body, to be released with wend_http_free (NULL when empty). Otherwise
/// returns the Win32 / WinHTTP error code, and there is nothing to release.
unsigned long wend_http_get(const wchar_t *host, const wchar_t *path, const wchar_t *user_agent,
                            const wchar_t *headers, int *status, unsigned char **body,
                            size_t *length);

void wend_http_free(unsigned char *body);

#ifdef __cplusplus
}
#endif

#endif
