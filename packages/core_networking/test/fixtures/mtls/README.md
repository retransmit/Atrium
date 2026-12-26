Throwaway certificates for the client-certificate tests. Not used anywhere else.

- `ca.pem`: test CA ("Atrium Test CA"). Its key was deleted after signing.
- `server.pem` / `server.key`: `localhost` / `127.0.0.1`, signed by the test CA.
- `client.p12`: "Atrium Test Client", signed by the test CA, password `atrium-test`.
- `other.p12`: "Other Client", signed by a different CA, password `atrium-test`.
- `not_p12.bin`: plain text, for the wrong-format case.

Made with OpenSSL 3.5:

    openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 36500 -subj "/CN=Atrium Test CA"
    openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=localhost"
    printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > san.ext
    openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out server.pem -days 36500 -extfile san.ext
    openssl req -newkey rsa:2048 -nodes -keyout client.key -out client.csr -subj "/CN=Atrium Test Client"
    openssl x509 -req -in client.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out client.pem -days 36500
    openssl pkcs12 -export -inkey client.key -in client.pem -out client.p12 -passout pass:atrium-test
    (other.p12: the same three steps with a second self-signed CA)
