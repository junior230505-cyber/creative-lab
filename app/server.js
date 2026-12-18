const http = require('http');
const PORT = process.env.PORT || 3000;
const VERSION = process.env.APP_VERSION || '1.0.0';
const COLOR = process.env.COLOR || 'unknown';

const server = http.createServer((req, res) => {
  if (req.url === '/health') {
    res.writeHead(200, {'Content-Type': 'application/json'});
    res.end(JSON.stringify({ status: 'ok', version: VERSION, color: COLOR }));
    return;
  }
  res.writeHead(200, {'Content-Type': 'text/plain'});
  res.end(`Hello from ${COLOR} — version ${VERSION}\n`);
});

server.listen(PORT, () => {
  console.log(`${COLOR} ${VERSION} started on port ${PORT}`);
});
