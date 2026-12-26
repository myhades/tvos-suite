// Only serve immutable resources named in the launcher catalog.
const paths = new Set(["/snoopy/v1/media.zip", "/snoopy/v1/halftone.png"]);

export default {
  async fetch(request, env) {
    const { pathname, search } = new URL(request.url);
    if (search || !paths.has(pathname)) return new Response(null, { status: 404 });
    const head = request.method === "HEAD";
    if (!head && request.method !== "GET")
      return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });

    const key = pathname.slice(1);
    const zip = key.endsWith(".zip");
    const range = !head && request.headers.get("Range");
    let slice;
    if (range) {
      const match = /^bytes=(\d+)-(\d+)$/.exec(range);
      const offset = Number(match?.[1]), end = Number(match?.[2]);
      if (!Number.isSafeInteger(offset) || !Number.isSafeInteger(end) ||
          offset > end || end - offset >= 256 * 1024 * 1024)
        return new Response(null, { status: 416 });
      slice = { offset, length: end - offset + 1 };
    } else if (zip && !head) {
      // The launcher requests bounded ranges. Avoid accidental full-archive transfers.
      return new Response("A byte range is required.", { status: 400 });
    }

    let object;
    try {
      object = head ? await env.MEDIA.head(key)
        : await env.MEDIA.get(key, slice ? { range: slice } : {});
    } catch (error) {
      // R2 throws when the requested start is outside the object.
      if (slice) {
        const info = await env.MEDIA.head(key);
        if (info && slice.offset >= info.size)
          return new Response(null, { status: 416, headers: { "Content-Range": `bytes */${info.size}` } });
      }
      throw error;
    }
    if (!object) return new Response(null, { status: 404 });
    const headers = new Headers({
      "Content-Type": zip ? "application/zip" : "image/png",
      "Cache-Control": "public, max-age=31536000, immutable, no-transform",
      "ETag": object.httpEtag,
      "Accept-Ranges": "bytes",
      "X-Content-Type-Options": "nosniff",
    });
    if (slice) {
      const { offset, length } = object.range;
      headers.set("Content-Range", `bytes ${offset}-${offset+length-1}/${object.size}`);
      headers.set("Content-Length", length);
    } else {
      headers.set("Content-Length", object.size);
    }
    return new Response(head ? null : object.body, { headers, status: slice ? 206 : 200 });
  },
};
