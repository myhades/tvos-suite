"""NVDEC NV12 planes -> Qt Quick framebuffer. No host readback on the CUDA path."""
import ctypes as C
import logging

from PyQt5.QtCore import QRect
from PyQt5.QtGui import (QImage, QOpenGLPaintDevice, QOpenGLShader,
                         QOpenGLShaderProgram, QOpenGLTexture, QPainter)
from PyQt5.QtQuick import QQuickFramebufferObject


class Copy2D(C.Structure):
    """CUDA_MEMCPY2D, driver API v2, 64-bit Windows."""
    _fields_ = [(name, C.c_uint if name.endswith("Type") else C.c_size_t) for name in (
        "srcX", "srcY", "srcType", "srcHost", "srcDevice", "srcArray", "srcPitch",
        "dstX", "dstY", "dstType", "dstHost", "dstDevice", "dstArray", "dstPitch",
        "width", "height")]


def check(result):
    if result:
        raise RuntimeError("CUDA/GL interop error %d" % result)


def upload(driver, planes, textures):
    ptr = C.c_void_p
    ctx = ptr()
    check(driver.cuPointerGetAttribute(C.byref(ctx), 1, ptr(planes[0].buffer_ptr)))
    check(driver.cuCtxPushCurrent_v2(ctx))
    resources = (ptr * 2)()
    try:
        for i, tex in enumerate(textures):
            handle = ptr()
            check(driver.cuGraphicsGLRegisterImage(C.byref(handle), tex.textureId(), 0x0DE1, 2))
            resources[i] = handle
        check(driver.cuGraphicsMapResources(2, resources, None))
        try:
            for i, plane in enumerate(planes):
                array = ptr()
                check(driver.cuGraphicsSubResourceGetMappedArray(C.byref(array), ptr(resources[i]), 0, 0))
                spec = Copy2D(srcType=2, srcDevice=plane.buffer_ptr, srcPitch=plane.line_size,
                              dstType=3, dstArray=array.value, width=1920, height=1080 >> i)
                check(driver.cuMemcpy2D_v2(C.byref(spec)))
        finally:
            check(driver.cuGraphicsUnmapResources(2, resources, None))
    finally:
        for resource in resources:
            if resource:
                driver.cuGraphicsUnregisterResource(ptr(resource))
        driver.cuCtxPopCurrent_v2(C.byref(ctx))


def texture(index):
    tex = QOpenGLTexture(QOpenGLTexture.Target2D)
    tex.setFormat(QOpenGLTexture.RG8_UNorm if index else QOpenGLTexture.R8_UNorm)
    tex.setSize(1920 >> index, 1080 >> index)
    tex.setMipLevels(1)
    tex.allocateStorage(QOpenGLTexture.RG if index else QOpenGLTexture.Red, QOpenGLTexture.UInt8)
    tex.setMinMagFilters(QOpenGLTexture.Linear, QOpenGLTexture.Linear)
    tex.setWrapMode(QOpenGLTexture.ClampToEdge)
    return tex


class ShelfRenderer(QQuickFramebufferObject.Renderer):
    def __init__(self):
        super().__init__()
        self.driver = self.program = self.frame = None

    def synchronize(self, item):
        self.frame = item.image
        self.window = item.window()
        self.failed = item.interopFailed

    def init(self):
        self.driver = C.WinDLL("nvcuda")
        self.textures = [texture(0), texture(1)]
        self.draw = C.WinDLL("opengl32").glDrawArrays
        shader = QOpenGLShaderProgram()
        shader.addShaderFromSourceCode(QOpenGLShader.Vertex, """#version 130
            out vec2 uv;
            void main(){
                uv = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
                gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
            }""")
        shader.addShaderFromSourceCode(QOpenGLShader.Fragment, """#version 130
            in vec2 uv;
            uniform sampler2D luma;
            uniform sampler2D chroma;
            out vec4 color;
            void main(){
                float y = (texture(luma,uv).r*255.0-16.0)/219.0;
                vec2 c = (texture(chroma,uv).rg*255.0-128.0)/224.0;
                color = vec4(y+1.5748*c.y, y-0.187324*c.x-0.468124*c.y, y+1.8556*c.x, 1.0);
            }""")
        if not shader.link():
            raise RuntimeError(shader.log())
        self.program = shader

    def render(self):
        if self.frame is None:
            return
        try:
            self.window.resetOpenGLState()
            # resetOpenGLState restores the window target, not this offscreen layer.
            self.framebufferObject().bind()
            if isinstance(self.frame, QImage):
                device = QOpenGLPaintDevice(self.framebufferObject().size())
                device.setPaintFlipped(True)
                painter = QPainter(device)
                painter.drawImage(QRect(0, 0, device.width(), device.height()), self.frame)
                painter.end()
                return
            if not self.program:
                self.init()
            upload(self.driver, self.frame.planes, self.textures)
            self.program.bind()
            self.program.setUniformValue("luma", 0)
            self.program.setUniformValue("chroma", 1)
            for i, texture_ in enumerate(self.textures):
                texture_.bind(i)
            self.draw(4, 0, 3)
            self.program.release()
        except Exception:
            logging.exception("Could not import GPU frame")
            self.failed.emit()
        finally:
            self.window.resetOpenGLState()
            self.frame = None
