// Remembers the game server's join address for the page in public/.
//
// The server sends its address here when it starts, and again every few minutes
// (fastdl.py does this). If it goes quiet for 15 minutes, the address is
// forgotten and the page says the server is off.
export default {
  async fetch(request, env) {
    if (new URL(request.url).pathname !== "/address.txt") {
      return env.ASSETS.fetch(request);
    }
    if (request.method === "PUT") {
      return save(request, env);
    }
    const address = await env.DATA.get("address");
    return reply(address ?? "off", address ? 200 : 503);
  },
};

async function save(request, env) {
  const key = (request.headers.get("Authorization") ?? "").replace("Bearer ", "");
  if (await sha256(key) !== env.KEY_HASH) {
    return reply("wrong key", 403);
  }
  const address = (await request.text()).trim();
  if (address === "off") {
    await env.DATA.delete("address");
  } else if (/^\d{1,3}(\.\d{1,3}){3}:\d{1,5}$/.test(address)) {
    await env.DATA.put("address", address, { expirationTtl: 15 * 60 });
  } else {
    return reply("not an address", 400);
  }
  return reply("saved", 200);
}

async function sha256(text) {
  const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(hash)].map(byte => byte.toString(16).padStart(2, "0")).join("");
}

function reply(text, status) {
  return new Response(text + "\n", { status, headers: { "Cache-Control": "no-store" } });
}
