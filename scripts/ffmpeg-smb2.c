/* SPDX-License-Identifier: LGPL-2.1-or-later */

#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <string.h>

#include <smb2/smb2.h>
#include <smb2/libsmb2.h>

#include "libavutil/avstring.h"
#include "libavutil/common.h"
#include "libavutil/error.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"
#include "internal.h"
#include "url.h"
#include "urldecode.h"

typedef struct SMBContext {
    const AVClass *class;
    struct smb2_context *client;
    struct smb2fh *file;
    struct smb2dir *directory;
    int64_t size;
    char *path;
    char *workgroup;
    int timeout;
    int truncate;
} SMBContext;

static int smb_error(SMBContext *s)
{
    int error = nterror_to_errno(smb2_get_nterror(s->client));
    return AVERROR(error > 0 ? error : EIO);
}

static int smb_close(URLContext *h)
{
    SMBContext *s = h->priv_data;
    int ret = 0;

    if (s->file)
        ret = smb2_close(s->client, s->file);
    if (s->directory)
        smb2_closedir(s->client, s->directory);
    if (s->client)
        smb2_destroy_context(s->client);
    s->file = NULL;
    s->directory = NULL;
    s->client = NULL;
    av_freep(&s->path);
    return ret;
}

static int smb_connect(URLContext *h, const char *url)
{
    SMBContext *s = h->priv_data;
    struct smb2_url *parsed;
    char *user = NULL, *password = NULL, *share = NULL;
    int ret = AVERROR(EINVAL);

    s->client = smb2_init_context();
    if (!s->client)
        return AVERROR(ENOMEM);
    parsed = smb2_parse_url(s->client, url);
    if (!parsed || !parsed->server || !parsed->share || !*parsed->share)
        goto end;

    ret = AVERROR(ENOMEM);
    if (parsed->user) {
        /* Separate the password before percent-decoding the two fields. */
        char *separator = strchr(parsed->user, ':');
        if (separator) {
            *separator = 0;
            password = ff_urldecode(separator + 1, 0);
            if (!password)
                goto end;
        }
        user = ff_urldecode(parsed->user, 0);
        if (!user)
            goto end;
    }
    share = ff_urldecode(parsed->share, 0);
    s->path = parsed->path ? ff_urldecode(parsed->path, 0) : av_strdup("");
    if (!share || !s->path)
        goto end;

    if (s->workgroup || parsed->domain)
        smb2_set_domain(s->client, s->workgroup ? s->workgroup : parsed->domain);
    if (user)
        smb2_set_user(s->client, user);
    if (password)
        smb2_set_password(s->client, password);
    if (s->timeout >= 0)
        smb2_set_timeout(s->client, s->timeout / 1000 + (s->timeout % 1000 != 0));
    /* The user and password are already set. Passing the user again can reload credentials. */
    ret = smb2_connect_share(s->client, parsed->server, share, NULL);

end:
    smb2_destroy_url(parsed);
    av_free(user);
    av_free(password);
    av_free(share);
    if (ret < 0)
        smb_close(h);
    return ret;
}

static int smb_open(URLContext *h, const char *url, int flags)
{
    SMBContext *s = h->priv_data;
    int mode = O_RDONLY;
    int ret = smb_connect(h, url);

    if (ret < 0)
        return ret;
    if (flags & AVIO_FLAG_WRITE) {
        mode = O_CREAT | ((flags & AVIO_FLAG_READ) ? O_RDWR : O_WRONLY);
        if (s->truncate)
            mode |= O_TRUNC;
    }

    s->file = smb2_open(s->client, s->path, mode);
    if (!s->file) {
        ret = smb_error(s);
        smb_close(h);
        return ret;
    }
    s->size = -1;
    if (!(flags & AVIO_FLAG_WRITE)) {
        s->size = smb2_lseek(s->client, s->file, 0, SEEK_END, NULL);
        smb2_lseek(s->client, s->file, 0, SEEK_SET, NULL);
    }
    return 0;
}

static int smb_read(URLContext *h, unsigned char *buffer, int size)
{
    SMBContext *s = h->priv_data;
    uint32_t count = FFMIN((uint32_t)size, smb2_get_max_read_size(s->client));
    int64_t offset = smb2_lseek(s->client, s->file, 0, SEEK_CUR, NULL);
    int ret;

    if (s->size >= 0 && offset >= 0) {
        if (offset >= s->size)
            return AVERROR_EOF;
        count = FFMIN((int64_t)count, s->size - offset);
    }
    ret = smb2_read(s->client, s->file, buffer, count);
    return ret ? ret : AVERROR_EOF;
}

static int smb_write(URLContext *h, const unsigned char *buffer, int size)
{
    SMBContext *s = h->priv_data;

    return smb2_write(s->client, s->file, buffer,
                      FFMIN((uint32_t)size, smb2_get_max_write_size(s->client)));
}

static int64_t smb_seek(URLContext *h, int64_t position, int whence)
{
    SMBContext *s = h->priv_data;

    if (whence == AVSEEK_SIZE) {
        struct smb2_stat_64 stat;
        int ret;

        if (s->size >= 0)
            return s->size;
        ret = smb2_fstat(s->client, s->file, &stat);
        if (ret < 0)
            return ret;
        return stat.smb2_size <= INT64_MAX ? (int64_t)stat.smb2_size : AVERROR(EOVERFLOW);
    }
    return smb2_lseek(s->client, s->file, position, whence, NULL);
}

static int smb_open_dir(URLContext *h)
{
    SMBContext *s = h->priv_data;
    int ret = smb_connect(h, h->filename);

    if (ret < 0)
        return ret;
    s->directory = smb2_opendir(s->client, s->path);
    if (!s->directory) {
        ret = smb_error(s);
        smb_close(h);
    }
    return ret;
}

static int smb_read_dir(URLContext *h, AVIODirEntry **next)
{
    SMBContext *s = h->priv_data;
    struct smb2dirent *item;
    AVIODirEntry *entry;

    *next = NULL;
    do {
        item = smb2_readdir(s->client, s->directory);
        if (!item)
            return 0;
    } while (!strcmp(item->name, ".") || !strcmp(item->name, ".."));

    entry = ff_alloc_dir_entry();
    if (!entry)
        return AVERROR(ENOMEM);
    entry->name = av_strdup(item->name);
    if (!entry->name) {
        avio_free_directory_entry(&entry);
        return AVERROR(ENOMEM);
    }
    if (item->st.smb2_type == SMB2_TYPE_DIRECTORY)
        entry->type = AVIO_ENTRY_DIRECTORY;
    else if (item->st.smb2_type == SMB2_TYPE_FILE)
        entry->type = AVIO_ENTRY_FILE;
    if (item->st.smb2_size <= INT64_MAX)
        entry->size = item->st.smb2_size;
    *next = entry;
    return 0;
}

#define IO (AV_OPT_FLAG_DECODING_PARAM | AV_OPT_FLAG_ENCODING_PARAM)
static const AVOption smb_options[] = {
    { "timeout", "socket I/O timeout in milliseconds", offsetof(SMBContext, timeout), AV_OPT_TYPE_INT, { .i64 = -1 }, -1, INT_MAX, IO },
    { "truncate", "truncate existing files on write", offsetof(SMBContext, truncate), AV_OPT_TYPE_BOOL, { .i64 = 1 }, 0, 1, AV_OPT_FLAG_ENCODING_PARAM },
    { "workgroup", "SMB workgroup or domain", offsetof(SMBContext, workgroup), AV_OPT_TYPE_STRING, { .str = NULL }, 0, 0, IO },
    { NULL },
};

static const AVClass smb_class = {
    .class_name = "libsmb2",
    .item_name  = av_default_item_name,
    .option     = smb_options,
    .version    = LIBAVUTIL_VERSION_INT,
};

/* Keep FFmpeg's existing SMB protocol name and registration on Android. */
const URLProtocol ff_libsmbclient_protocol = {
    .name            = "smb",
    .url_open        = smb_open,
    .url_read        = smb_read,
    .url_write       = smb_write,
    .url_seek        = smb_seek,
    .url_close       = smb_close,
    .url_open_dir    = smb_open_dir,
    .url_read_dir    = smb_read_dir,
    .url_close_dir   = smb_close,
    .priv_data_size  = sizeof(SMBContext),
    .priv_data_class = &smb_class,
    .flags           = URL_PROTOCOL_FLAG_NETWORK,
};
