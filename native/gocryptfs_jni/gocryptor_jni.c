#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "libgocryptfs.h"

static char *copy_utf8(JNIEnv *env, jbyteArray bytes) {
    if (bytes == NULL) return NULL;
    jsize len = (*env)->GetArrayLength(env, bytes);
    char *out = (char *)malloc((size_t)len + 1);
    if (out == NULL) return NULL;
    if (len > 0) {
        (*env)->GetByteArrayRegion(env, bytes, 0, len, (jbyte *)out);
    }
    out[len] = 0;
    return out;
}

JNIEXPORT jint JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_openFile(JNIEnv *env, jobject thiz, jint sessionId, jbyteArray path) {
    (void)thiz;
    char *cpath = copy_utf8(env, path);
    if (cpath == NULL) return -1;
    char err[256];
    err[0] = 0;
    jint h = gcf_api_open_file(sessionId, cpath, err, (int)sizeof(err));
    free(cpath);
    return h;
}

JNIEXPORT jlong JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_fileSize(JNIEnv *env, jobject thiz, jint sessionId, jbyteArray path) {
    (void)thiz;
    char *cpath = copy_utf8(env, path);
    if (cpath == NULL) return -1;
    uint32_t mode = 0;
    uint64_t size = 0;
    int64_t mtime = 0;
    int rc = gcf_api_stat(sessionId, cpath, &mode, &size, &mtime);
    free(cpath);
    if (rc != 0) return -1;
    return (jlong)size;
}

JNIEXPORT jboolean JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_exists(JNIEnv *env, jobject thiz, jint sessionId, jbyteArray path) {
    (void)thiz;
    char *cpath = copy_utf8(env, path);
    if (cpath == NULL) return JNI_FALSE;
    uint32_t mode = 0;
    uint64_t size = 0;
    int64_t mtime = 0;
    int rc = gcf_api_stat(sessionId, cpath, &mode, &size, &mtime);
    free(cpath);
    return rc == 0 ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jint JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_createFile(JNIEnv *env, jobject thiz, jint sessionId, jbyteArray path, jint mode) {
    (void)thiz;
    char *cpath = copy_utf8(env, path);
    if (cpath == NULL) return -1;
    char err[256];
    err[0] = 0;
    jint h = gcf_api_create_file(sessionId, cpath, (uint32_t)mode, err, (int)sizeof(err));
    free(cpath);
    return h;
}

JNIEXPORT jint JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_read(JNIEnv *env, jobject thiz, jint sessionId, jint handle, jlong offset, jbyteArray buffer, jint length) {
    (void)thiz;
    if (buffer == NULL || length <= 0) return 0;
    jbyte *elems = (*env)->GetByteArrayElements(env, buffer, NULL);
    if (elems == NULL) return -1;
    jint n = gcf_api_read(sessionId, handle, (uint64_t)offset, (void *)elems, length);
    (*env)->ReleaseByteArrayElements(env, buffer, elems, 0);
    return n;
}

JNIEXPORT jint JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_write(JNIEnv *env, jobject thiz, jint sessionId, jint handle, jlong offset, jbyteArray buffer, jint length) {
    (void)thiz;
    if (buffer == NULL || length <= 0) return 0;
    jbyte *elems = (*env)->GetByteArrayElements(env, buffer, NULL);
    if (elems == NULL) return -1;
    jint n = gcf_api_write(sessionId, handle, (uint64_t)offset, (void *)elems, length);
    (*env)->ReleaseByteArrayElements(env, buffer, elems, JNI_ABORT);
    return n;
}

JNIEXPORT jint JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_unlink(JNIEnv *env, jobject thiz, jint sessionId, jbyteArray path) {
    (void)thiz;
    char *cpath = copy_utf8(env, path);
    if (cpath == NULL) return -1;
    char err[256];
    err[0] = 0;
    jint rc = gcf_api_unlink(sessionId, cpath, err, (int)sizeof(err));
    free(cpath);
    return rc;
}

JNIEXPORT void JNICALL
Java_dev_gocryptor_app_video_GocryptfsNative_closeFile(JNIEnv *env, jobject thiz, jint sessionId, jint handle) {
    (void)env;
    (void)thiz;
    gcf_api_close_file(sessionId, handle);
}
