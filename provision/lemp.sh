#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "=== [1/4] Instalando pila LEMP (Nginx, PHP-FPM, MariaDB) ==="
apt-get update -y
apt-get install -y nginx mariadb-server \
    php-fpm php-mysql php-curl php-gd php-mbstring \
    php-xml php-xmlrpc php-soap php-intl php-zip unzip curl

# Detectar versión de PHP instalada (8.2 en Debian 12)
PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')

echo "=== [2/4] Configurando PHP-FPM (64MB upload y seguridad cgi.fix_pathinfo) ==="
PHP_INI="/etc/php/${PHP_VER}/fpm/php.ini"
sed -i 's/^upload_max_filesize.*/upload_max_filesize = 64M/' "$PHP_INI"
sed -i 's/^post_max_size.*/post_max_size = 64M/' "$PHP_INI"
sed -i 's/^memory_limit.*/memory_limit = 256M/' "$PHP_INI"
sed -i 's/^;cgi.fix_pathinfo=1/cgi.fix_pathinfo=0/' "$PHP_INI"

echo "=== [3/4] Configurando MariaDB (solo acceso local) ==="
MARIADB_CONF="/etc/mysql/mariadb.conf.d/50-server.cnf"
sed -i 's/^bind-address.*/bind-address = 127.0.0.1/' "$MARIADB_CONF"

systemctl enable --now mariadb

# Creación idempotente de base de datos y usuario con permisos exclusivos
mariadb -e "CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
mariadb -e "CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';"
mariadb -e "GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';"
mariadb -e "FLUSH PRIVILEGES;"

echo "=== [4/4] Configurando Nginx inicial ==="
mkdir -p /var/www/wordpress
chown -R www-data:www-data /var/www/wordpress

# Ajustar client_max_body_size a 64M globalmente
if ! grep -q "client_max_body_size" /etc/nginx/nginx.conf; then
    sed -i '/http {/a \    client_max_body_size 64M;' /etc/nginx/nginx.conf
fi

cat <<EOF > /etc/nginx/sites-available/wordpress
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name localhost;
    root /var/www/wordpress;
    index index.php index.html;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php${PHP_VER}-fpm.sock;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress

nginx -t
systemctl restart "php${PHP_VER}-fpm"
systemctl restart nginx

