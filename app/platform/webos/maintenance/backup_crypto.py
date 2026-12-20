"""Use libcrypto on webOS builds without the Python cryptography package."""

import ctypes as c


def library():
    for name in ("libcrypto.so.3", "libcrypto.so.1.1", "libcrypto.so"):
        try:
            return c.CDLL(name)
        except OSError:
            pass
    raise RuntimeError("OpenSSL unavailable")


def check(ok):
    if ok != 1:
        raise ValueError("Archive operation failed")


class OpenSSLCipher:
    def __init__(self, password, salt):
        lib = self.lib = library()
        ptr = c.c_void_p
        lib.EVP_PBE_scrypt.argtypes = [
            ptr,
            c.c_size_t,
            ptr,
            c.c_size_t,
            *([c.c_uint64] * 4),
            ptr,
            c.c_size_t,
        ]
        lib.EVP_CIPHER_CTX_new.restype = ptr
        lib.EVP_aes_256_gcm.restype = ptr
        lib.EVP_CIPHER_CTX_free.argtypes = [ptr]
        lib.EVP_CIPHER_CTX_ctrl.argtypes = [ptr, c.c_int, c.c_int, ptr]
        lib.EVP_CipherInit_ex.argtypes = [ptr, ptr, ptr, ptr, ptr, c.c_int]
        lib.EVP_CipherUpdate.argtypes = [ptr, ptr, c.POINTER(c.c_int), ptr, c.c_int]
        lib.EVP_CipherFinal_ex.argtypes = [ptr, ptr, c.POINTER(c.c_int)]
        self.key = c.create_string_buffer(32)
        check(
            lib.EVP_PBE_scrypt(
                password,
                len(password),
                salt,
                len(salt),
                65536,
                8,
                1,
                96 * 1024**2,
                self.key,
                32,
            )
        )

    def encrypt(self, nonce, data, header):
        return self.process(nonce, data, header, True)

    def decrypt(self, nonce, data, header):
        return self.process(nonce, data, header, False)

    def process(self, nonce, data, header, encrypt):
        if (
            len(nonce) != 12
            or len(data) > 2**31 - 1
            or (not encrypt and len(data) < 16)
        ):
            raise ValueError("Invalid archive")
        lib = self.lib
        ctx = lib.EVP_CIPHER_CTX_new()
        if not ctx:
            raise MemoryError()
        try:
            check(
                lib.EVP_CipherInit_ex(
                    ctx, lib.EVP_aes_256_gcm(), None, self.key, nonce, int(encrypt)
                )
            )
            size = c.c_int()
            check(lib.EVP_CipherUpdate(ctx, None, c.byref(size), header, len(header)))
            if not encrypt:
                data, tag = data[:-16], data[-16:]
                check(
                    lib.EVP_CIPHER_CTX_ctrl(ctx, 0x11, 16, tag)
                )  # EVP_CTRL_AEAD_SET_TAG
            out = c.create_string_buffer(len(data) + 16)
            check(lib.EVP_CipherUpdate(ctx, out, c.byref(size), data, len(data)))
            used = size.value
            check(lib.EVP_CipherFinal_ex(ctx, c.byref(out, used), c.byref(size)))
            result = out.raw[: used + size.value]
            if encrypt:
                tag = c.create_string_buffer(16)
                check(
                    lib.EVP_CIPHER_CTX_ctrl(ctx, 0x10, 16, tag)
                )  # EVP_CTRL_AEAD_GET_TAG
                result += tag.raw
            return result
        finally:
            lib.EVP_CIPHER_CTX_free(ctx)
