const http = require("http");
const opts = (r) => ({ host: "127.0.0.1", port: r.url.startsWith("/ws/") ? 4000 : 3000, path: r.url, method: r.method, headers: r.headers });
const server = http.createServer((req, res) => {
  const p = http.request(opts(req), (r) => { res.writeHead(r.statusCode, r.headers); r.pipe(res); });
  p.on("error", () => { res.writeHead(502); res.end(); });
  req.pipe(p);
});
server.on("upgrade", (req, sock, head) => {
  const p = http.request(opts(req));
  sock.on("error", () => p.destroy());
  p.on("upgrade", (r, up, upHead) => {
    let h = "HTTP/1.1 101 Switching Protocols\r\n";
    for (let i = 0; i < r.rawHeaders.length; i += 2) h += r.rawHeaders[i] + ": " + r.rawHeaders[i + 1] + "\r\n";
    sock.write(h + "\r\n");
    if (upHead.length) sock.write(upHead);
    if (head.length) up.write(head);
    up.on("error", () => sock.destroy());
    sock.on("error", () => up.destroy());
    up.pipe(sock).pipe(up);
  });
  p.on("response", (r) => sock.end(`HTTP/1.1 ${r.statusCode} Error\r\nConnection: close\r\n\r\n`));
  p.on("error", () => sock.destroy());
  p.end();
});
server.listen(8088, "127.0.0.1");
