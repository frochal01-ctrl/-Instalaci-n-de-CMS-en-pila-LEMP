#!/usr/bin/env bash
set -euo pipefail

PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
WP_DIR="/var/www/wordpress"

echo "=== [1/4] Ocultando versión de Nginx y PHP ==="
sed -i 's/# server_tokens off;/server_tokens off;/' /etc/nginx/nginx.conf
sed -i 's/^expose_php.*/expose_php = Off/' "/etc/php/${PHP_VER}/fpm/php.ini"

echo "=== [2/4] Prohibiendo edición de temas/plugins y ocultando versión de WP ==="
# Instalar plugin para limitar intentos de inicio de sesión
sudo -u www-data wp --path="$WP_DIR" plugin install limit-login-attempts-reloaded --activate
sudo -u www-data wp --path="$WP_DIR" config set DISALLOW_FILE_EDIT true --raw

# Añadir filtro en el functions.php del tema activo (Astra) para eliminar meta generator
# Añadir filtro en el functions.php del tema activo (Astra) para eliminar meta generator y sitemap de usuarios
THEME_FUNCTIONS="${WP_DIR}/wp-content/themes/astra/functions.php"
if [ -f "$THEME_FUNCTIONS" ] && ! grep -q "wp_generator" "$THEME_FUNCTIONS"; then
    cat <<'EOF' >> "$THEME_FUNCTIONS"

// Ocultar versión de WordPress en cabeceras y feeds
remove_action('wp_head', 'wp_generator');
add_filter('the_generator', '__return_empty_string');

// Desactivar el sitemap XML de usuarios para evitar enumeración
add_filter('wp_sitemaps_add_provider', function($provider, $name) {
    return ($name === 'users') ? false : $provider;
}, 10, 2);
EOF
    chown www-data:www-data "$THEME_FUNCTIONS"
    chmod 644 "$THEME_FUNCTIONS"
fi

echo "=== [3/4] Eliminando ficheros informativos innecesarios ==="
rm -f "${WP_DIR}/readme.html"
rm -f "${WP_DIR}/license.txt"
rm -f "${WP_DIR}/wp-config-sample.php"

echo "=== [4/4] Bloqueando xmlrpc.php y cabeceras de seguridad en Nginx ==="
cat <<EOF > /etc/nginx/snippets/wp-security.conf
add_header X-Frame-Options "SAMEORIGIN" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;

location = /xmlrpc.php {
    deny all;
    access_log off;
    log_not_found off;
}

location ~* /wp-content/uploads/.*\.php\$ {
    deny all;
}

# Bloquear enumeración de usuarios por ?author=N y REST API
if (\$args ~* "^author=\d+") {
    return 403;
}

location ~* ^/wp-json/wp/v2/users {
    deny all;
}
EOF


if ! grep -q "snippets/wp-security.conf" /etc/nginx/sites-available/wordpress; then
    sed -i '/ssl_ciphers HIGH:!aNULL:!MD5;/a \    include snippets/wp-security.conf;' /etc/nginx/sites-available/wordpress
fi

chmod 640 "${WP_DIR}/wp-config.php"
nginx -t
systemctl restart "php${PHP_VER}-fpm"
systemctl reload nginx

