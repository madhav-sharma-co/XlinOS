// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: GPL-3.0-or-later
// Asks Mesa for an OpenGL context without a screen (EGL surfaceless), draws one colour into a buffer and reads it
// back. Prints the renderer's name.
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <stdio.h>

#define FAIL(what) do { fprintf(stderr, "egl-test: %s failed (0x%x)\n", what, eglGetError()); return 1; } while (0)

int main(void) {
	EGLDisplay dpy = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
	if (dpy == EGL_NO_DISPLAY || !eglInitialize(dpy, NULL, NULL)) FAIL("eglInitialize");
	eglBindAPI(EGL_OPENGL_ES_API);
	const EGLint ctx_attr[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
	EGLContext ctx = eglCreateContext(dpy, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, ctx_attr);
	if (ctx == EGL_NO_CONTEXT || !eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx)) FAIL("context");
	GLuint tex, fbo;
	glGenTextures(1, &tex);
	glBindTexture(GL_TEXTURE_2D, tex);
	glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
	glGenFramebuffers(1, &fbo);
	glBindFramebuffer(GL_FRAMEBUFFER, fbo);
	glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
	if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) FAIL("framebuffer");
	glClearColor(0.0f, 1.0f, 0.0f, 1.0f);
	glClear(GL_COLOR_BUFFER_BIT);
	unsigned char p[4] = { 0 };
	glReadPixels(1, 1, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, p);
	if (p[0] != 0 || p[1] != 255 || p[2] != 0) FAIL("reading the drawn colour back");
	printf("renderer: %s\nversion: %s\n", (const char *)glGetString(GL_RENDERER), (const char *)glGetString(GL_VERSION));
	return 0;
}
