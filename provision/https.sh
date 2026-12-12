#!/usr/bin/env bash
set -euo pipefail

PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
SSL_DIR="/etc/nginx/ssl"
mkdir -p "$SSL_DIR"

echo "=== [1/3] Generando certificado autofirmado con SAN para localhost ==="
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout "${SSL_DIR}/wordpress.key" \
    -out "${SSL_DIR}/wordpress.crt" \
    -subj "/C=ES/ST=Andalucia/L=Almeria/O=IAW/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"

chmod 600 "${SSL_DIR}/wordpress.key"

echo "=== [2/3] Configurando Nginx con redirección HTTP->HTTPS (:8443) y HTTP/2 ==="
cat <<EOF > /etc/nginx/sites-available/wordpress
# Bloque HTTP: Redirección explícita manteniendo el puerto mapeado 8443 del anfitrión
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name localhost;

    return 301 https://\$host:8443\$request_uri;
}

# Bloque HTTPS con HTTP/2 activo
server {
    listen 443 ssl http2 default_server;
    listen [::]:443 ssl http2 default_server;
    server_name localhost;

    root /var/www/wordpress;
    index index.php index.html;

    ssl_certificate ${SSL_DIR}/wordpress.crt;
    ssl_certificate_key ${SSL_DIR}/wordpress.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php${PHP_VER}-fpm.sock;
        fastcgi_param HTTPS on;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

echo "=== [3/3] Asegurando URLs HTTPS y evitando contenido mixto en WordPress ==="
WP_DIR="/var/www/wordpress"
sudo -u www-data wp --path="$WP_DIR" option update home "https://localhost:8443"
sudo -u www-data wp --path="$WP_DIR" option update siteurl "https://localhost:8443"
sudo -u www-data wp --path="$WP_DIR" config set FORCE_SSL_ADMIN true --raw

# Forzar detección de HTTPS en PHP detrás de mapeo de puertos
if ! grep -q "HTTP_X_FORWARDED_PROTO" "${WP_DIR}/wp-config.php"; then
    sed -i "/\/\* That's all, stop editing/i \$_SERVER['HTTPS'] = 'on';" "${WP_DIR}/wp-config.php"
fi

chmod 640 "${WP_DIR}/wp-config.php"

nginx -t
systemctl reload nginx

