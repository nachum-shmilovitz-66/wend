#include "include/CWinHTTP.h"

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <stdlib.h>

// Each stage (resolve, connect, send, receive) gets this long, as on macOS.
#define WEND_HTTP_TIMEOUT_MS 15000

// 30 releases with their notes come to well under 1 MB; anything near this isn't that.
#define WEND_HTTP_MAX_BODY (4u * 1024u * 1024u)

/// GetLastError, but never 0: 0 means success to the caller.
static unsigned long last_error(void) {
    DWORD error = GetLastError();
    return error != 0 ? error : ERROR_GEN_FAILURE;
}

static unsigned long read_body(HINTERNET request, unsigned char **body, size_t *length) {
    unsigned char *buffer = NULL;
    size_t used = 0;
    size_t capacity = 0;

    for (;;) {
        if (capacity - used < 16384) {
            size_t wanted = capacity == 0 ? 65536 : capacity * 2;
            unsigned char *grown = realloc(buffer, wanted);
            if (grown == NULL) {
                free(buffer);
                return ERROR_NOT_ENOUGH_MEMORY;
            }
            buffer = grown;
            capacity = wanted;
        }

        DWORD received = 0;
        if (!WinHttpReadData(request, buffer + used, 16384, &received)) {
            unsigned long error = last_error();
            free(buffer);
            return error;
        }
        if (received == 0) {
            break;   // the end of the answer
        }
        used += received;
        if (used > WEND_HTTP_MAX_BODY) {
            free(buffer);
            return ERROR_FILE_TOO_LARGE;
        }
    }

    if (used == 0) {
        free(buffer);
        buffer = NULL;
    }
    *body = buffer;
    *length = used;
    return 0;
}

unsigned long wend_http_get(const wchar_t *host, const wchar_t *path, const wchar_t *user_agent,
                            const wchar_t *headers, int *status, unsigned char **body,
                            size_t *length) {
    HINTERNET session = NULL;
    HINTERNET connection = NULL;
    HINTERNET request = NULL;
    unsigned long error = 0;

    *status = 0;
    *body = NULL;
    *length = 0;

    // AUTOMATIC_PROXY (Windows 8.1+) follows the user's proxy settings, scripts included.
    session = WinHttpOpen(user_agent, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                          WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (session == NULL) {
        error = last_error();
        goto done;
    }
    if (!WinHttpSetTimeouts(session, WEND_HTTP_TIMEOUT_MS, WEND_HTTP_TIMEOUT_MS,
                            WEND_HTTP_TIMEOUT_MS, WEND_HTTP_TIMEOUT_MS)) {
        error = last_error();
        goto done;
    }

    connection = WinHttpConnect(session, host, INTERNET_DEFAULT_HTTPS_PORT, 0);
    if (connection == NULL) {
        error = last_error();
        goto done;
    }

    // WINHTTP_FLAG_SECURE is TLS with WinHTTP's normal certificate checks, and its default
    // redirect policy never follows https to http.
    request = WinHttpOpenRequest(connection, L"GET", path, NULL, WINHTTP_NO_REFERER,
                                 WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE);
    if (request == NULL) {
        error = last_error();
        goto done;
    }

    if (!WinHttpSendRequest(request, headers, (DWORD)-1L, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) ||
        !WinHttpReceiveResponse(request, NULL)) {
        error = last_error();
        goto done;
    }

    DWORD code = 0;
    DWORD size = sizeof code;
    if (!WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                             WINHTTP_HEADER_NAME_BY_INDEX, &code, &size,
                             WINHTTP_NO_HEADER_INDEX)) {
        error = last_error();
        goto done;
    }

    error = read_body(request, body, length);
    if (error == 0) {
        *status = (int)code;
    }

done:
    if (request != NULL) {
        WinHttpCloseHandle(request);
    }
    if (connection != NULL) {
        WinHttpCloseHandle(connection);
    }
    if (session != NULL) {
        WinHttpCloseHandle(session);
    }
    return error;
}

void wend_http_free(unsigned char *body) {
    free(body);
}
