# Test TLS certificate

A self-signed certificate for `localhost` and `127.0.0.1`, used only by
`Crawly.FetcherTestSite` to serve its pages over HTTPS in tests. The key is
not a secret: it protects nothing.

Generated with:

```bash
openssl req -x509 -newkey rsa:2048 -nodes -days 36500 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
  -keyout key.pem -out cert.pem
```
