#include "BoundProbe.h"
#include <arpa/inet.h>
#include <curl/curl.h>
#include <net/if.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <strings.h>
#include <sys/socket.h>
#include <unistd.h>

struct transfer {
    unsigned int index;
    size_t target;
    size_t received;
};

static pthread_once_t curl_once = PTHREAD_ONCE_INIT;
static CURLcode init_result;
static void initialize_curl(void) { init_result = curl_global_init(CURL_GLOBAL_DEFAULT); }

// Binding a source IP alone can still send a packet via the other interface
// when both interfaces share a subnet. Bind the socket's outgoing interface.
static curl_socket_t open_bound(void *context, curlsocktype purpose,
                                struct curl_sockaddr *address) {
    struct transfer *t = context;
    if (purpose != CURLSOCKTYPE_IPCXN ||
        (address->family != AF_INET && address->family != AF_INET6))
        return CURL_SOCKET_BAD;
    int fd = socket(address->family, address->socktype, address->protocol);
    if (fd < 0) return CURL_SOCKET_BAD;
    int ipv4 = address->family == AF_INET;
    if (setsockopt(fd, ipv4 ? IPPROTO_IP : IPPROTO_IPV6,
                   ipv4 ? IP_BOUND_IF : IPV6_BOUND_IF, &t->index, sizeof(t->index)) < 0) {
        close(fd);
        return CURL_SOCKET_BAD;
    }
    return fd;
}

static size_t count_body(char *data, size_t size, size_t count, void *context) {
    (void)data;
    struct transfer *t = context;
    size_t length = size * count;
    size_t remaining = t->target - t->received;
    if (length > remaining) {
        // A custom server may ignore Range. Stop reading once the sample is full.
        t->received = t->target;
        return 0;
    }
    t->received += length;
    return length;
}

int measure_download(const char *device, const char *url, size_t bytes,
                     double *mbps, char *source, size_t source_size,
                     char *error, size_t error_size) {
    source[0] = error[0] = 0;
    *mbps = 0;
    struct transfer t = { .index = if_nametoindex(device), .target = bytes };
    if (strncasecmp(url, "https://", 8) != 0) {
        snprintf(error, error_size, "An HTTPS test URL is required");
        return 1;
    }
    if (!t.index || !bytes) {
        snprintf(error, error_size, "Interface or sample size unavailable");
        return 1;
    }
    pthread_once(&curl_once, initialize_curl);
    CURL *curl = init_result == CURLE_OK ? curl_easy_init() : NULL;
    if (!curl) {
        snprintf(error, error_size, "Could not initialize libcurl");
        return 1;
    }
    char range[64];
    snprintf(range, sizeof(range), "0-%zu", bytes - 1);
    CURLcode result;
#define OPTION(name, value) do { result = curl_easy_setopt(curl, name, value); \
    if (result != CURLE_OK) goto finished; } while (0)
    OPTION(CURLOPT_URL, url);
    OPTION(CURLOPT_PROXY, "");
    OPTION(CURLOPT_NOSIGNAL, 1L);
    OPTION(CURLOPT_CONNECTTIMEOUT_MS, 3500L);
    OPTION(CURLOPT_TIMEOUT_MS, 10000L);
    OPTION(CURLOPT_RANGE, range);
    OPTION(CURLOPT_OPENSOCKETFUNCTION, open_bound);
    OPTION(CURLOPT_OPENSOCKETDATA, &t);
    OPTION(CURLOPT_WRITEFUNCTION, count_body);
    OPTION(CURLOPT_WRITEDATA, &t);
    OPTION(CURLOPT_USERAGENT, "NetPref/1");
    result = curl_easy_perform(curl);
finished:;
    long status = 0;
    curl_off_t first = 0, total = 0;
    char *local_ip = NULL;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    curl_easy_getinfo(curl, CURLINFO_STARTTRANSFER_TIME_T, &first);
    curl_easy_getinfo(curl, CURLINFO_TOTAL_TIME_T, &total);
    curl_easy_getinfo(curl, CURLINFO_LOCAL_IP, &local_ip);
    if (result != CURLE_OK && !(result == CURLE_WRITE_ERROR && t.received == bytes)) {
        snprintf(error, error_size, "%s", curl_easy_strerror(result));
    } else if (status != 200 && status != 206) {
        snprintf(error, error_size, "HTTP %ld from test server", status);
    } else if (t.received != bytes || !first || total <= first) {
        snprintf(error, error_size, "Incomplete or untimed sample (%zu of %zu bytes)", t.received, bytes);
    } else {
        // Bytes * 8 / microseconds gives decimal megabits per second.
        *mbps = 8.0 * bytes / (double)(total - first);
        snprintf(source, source_size, "%s", local_ip ? local_ip : "");
    }
    curl_easy_cleanup(curl);
    return error[0] != 0;
}
