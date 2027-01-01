// What is different from mbedtls' own settings.

// OpenVPN checks the server in its own way: by who signed its certificate, what it is for, and the
// name in the file, which is often not the one it was called by.
#define MBEDTLS_SSL_CLI_ALLOW_WEAK_CERTIFICATE_VERIFICATION_WITHOUT_HOSTNAME
