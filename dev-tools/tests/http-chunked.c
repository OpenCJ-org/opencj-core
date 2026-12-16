/* Exercise the production HTTP chunked-response decoder with in-memory responses.
 * run-snapshot-recovery.py copies HTTP_ProcessChunkedEncoding and the engine's
 * HTTP_ limit definitions out of httpftp.c into http-chunked-under-test.c; no
 * socket is opened. A crash ends the fixture with a non-zero exit, which the
 * runner reports as a failure. */
#include "qcommon.h"
#include "msg.h"
#include "httpftp.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "http-chunked-under-test.c"

enum
{
    ResponseBufferBytes = 4096,
    ResultIncomplete = 0,
    ResultComplete = 1,
    ResultRefused = -1
};

static const char *const RESPONSE_HEADER =
    "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n";

static byte responseBuffer[ResponseBufferBytes + 1];
static ftRequest_t request;
static int failures;

void QDECL Com_Printf(conChannel_t outputChannel, const char *format, ...)
{
}

void QDECL Com_PrintError(conChannel_t outputChannel, const char *format, ...)
{
}

void QDECL Com_Error(int code, const char *format, ...)
{
    exit(3);
}

qboolean Assert_MyHandler(const char *expression, const char *file, int line,
                          const char *functionName, const char *format, ...)
{
    fprintf(stderr, "Assertion: %s at %s:%d\n", expression, file, line);
    exit(4);
}

static void check(const char *name, int passed)
{
    printf("%s: %s\n", passed ? "PASS" : "FAIL", name);
    fflush(stdout);
    failures += !passed;
}

/* Put a whole response (header and body as received) into a fresh request. */
static void receiveResponse(const char *body)
{
    size_t headerBytes = strlen(RESPONSE_HEADER);
    size_t bodyBytes = strlen(body);
    memset(&request, 0, sizeof(request));
    memset(responseBuffer, 0, sizeof(responseBuffer));
    MSG_Init(&request.recvmsg, responseBuffer, ResponseBufferBytes);
    memcpy(responseBuffer, RESPONSE_HEADER, headerBytes);
    memcpy(responseBuffer + headerBytes, body, bodyBytes);
    request.recvmsg.cursize = (int)(headerBytes + bodyBytes);
    request.headerLength = (int)headerBytes;
    request.chunkedEncoding = 1;
    request.finallen = -1;
}

static const char *decodedBody(void)
{
    return (const char *)responseBuffer + request.headerLength;
}

int main(void)
{
    int result;

    receiveResponse("5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n");
    result = HTTP_ProcessChunkedEncoding(&request, qfalse);
    check("ordinary chunks decode completely", result == ResultComplete);
    check("decoded body joins the chunks",
          request.contentLength == 11 && strcmp(decodedBody(), "hello world") == 0);

    receiveResponse("5\r\nhel");
    result = HTTP_ProcessChunkedEncoding(&request, qfalse);
    check("a chunk still arriving waits for more data", result == ResultIncomplete);
    receiveResponse("5\r\nhel");
    result = HTTP_ProcessChunkedEncoding(&request, qtrue);
    check("a chunk cut off by a closed connection fails", result == ResultRefused);

    receiveResponse("7fffffff\r\nabc\r\n0\r\n\r\n");
    result = HTTP_ProcessChunkedEncoding(&request, qfalse);
    check("a chunk size near the integer limit is refused", result == ResultRefused);

    receiveResponse("ffffffff\r\nabc\r\n0\r\n\r\n");
    result = HTTP_ProcessChunkedEncoding(&request, qfalse);
    check("a chunk size beyond the response limit is refused", result == ResultRefused);

    receiveResponse("zz\r\nabc\r\n0\r\n\r\n");
    result = HTTP_ProcessChunkedEncoding(&request, qfalse);
    check("a chunk size that is not a number is refused", result == ResultRefused);

    receiveResponse("3\r\nabcXY0\r\n\r\n");
    result = HTTP_ProcessChunkedEncoding(&request, qfalse);
    check("chunk data without its line break is refused", result == ResultRefused);

    return failures ? 1 : 0;
}
