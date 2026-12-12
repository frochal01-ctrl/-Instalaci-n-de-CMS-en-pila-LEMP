#!/usr/bin/env bash
set -euo pipefail

echo "=== [1/4] Instalando WP-CLI ==="
if [ ! -f /usr/local/bin/wp ]; then
    DOMINIO="github.com"
    RUTA="wp-cli/wp-cli/releases/download/v3.0.1/wp-cli-3.0.1.phar"
    curl -fsSL "https://${DOMINIO}/${RUTA}" -o wp-cli.phar
    chmod +x wp-cli.phar
    mv wp-cli.phar /usr/local/bin/wp
fi

WP_DIR="/var/www/wordpress"
wp_exec() {
    sudo -u www-data wp --path="$WP_DIR" "$@"
}

echo "=== [2/4] Descargando e instalando WordPress en español ==="
if [ ! -f "${WP_DIR}/wp-config.php" ]; then
    wp_exec core download --force
    wp_exec config create \
        --dbname="${DB_NAME}" \
        --dbuser="${DB_USER}" \
        --dbpass="${DB_PASSWORD}" \
        --dbhost="127.0.0.1"

    wp_exec core install \
        --url="${WP_URL}" \
        --title="${SITE_TITLE}" \
        --admin_user="${WP_ADMIN_USER}" \
        --admin_password="${WP_ADMIN_PASSWORD}" \
        --admin_email="${WP_ADMIN_EMAIL}" \
        --skip-email

    # Instalar y activar el idioma español de España
    wp_exec language core install es_ES --activate
fi

echo "=== [3/4] Configurando ajustes, tema, plugins, usuarios y contenido ==="
# Zona horaria y enlaces permanentes
wp_exec option update timezone_string "Europe/Madrid"
wp_exec option update blogdescription "Despliegue LEMP automatizado con Vagrant y WP-CLI"
wp_exec rewrite structure '/%postname%/' --hard

# Instalar y activar un tema distinto al por defecto (ej. Astra)
wp_exec theme install astra --activate

# Instalar y activar al menos dos plugins funcionales
wp_exec plugin install classic-editor wp-super-cache --activate

# Creación de los 3 usuarios adicionales (editor, autor, colaborador)
wp_exec user create "${WP_EDITOR_USER}" "${WP_EDITOR_EMAIL}" --role=editor --user_pass="${WP_EDITOR_PASS}" || true
wp_exec user create "${WP_AUTHOR_USER}" "${WP_AUTHOR_EMAIL}" --role=author --user_pass="${WP_AUTHOR_PASS}" || true
wp_exec user create "${WP_CONTRIBUTOR_USER}" "${WP_CONTRIBUTOR_EMAIL}" --role=contributor --user_pass="${WP_CONTRIBUTOR_PASS}" || true

# Creación de una página y dos entradas
wp_exec post create --post_type=page --post_title="Acerca del Proyecto" \
    --post_content="Esta infraestructura LEMP ha sido aprovisionada íntegramente con Vagrant y WP-CLI." \
    --post_status=publish

wp_exec post create --post_type=post --post_title="Primer artículo: Arquitectura LEMP" \
    --post_content="Nginx, PHP-FPM y MariaDB trabajando bajo Debian 12 con HTTP/2." \
    --post_status=publish

wp_exec post create --post_type=post --post_title="Segundo artículo: Seguridad en WordPress" \
    --post_content="Hardening aplicado tras auditoría de vulnerabilidades con WPScan." \
    --post_status=publish

echo "=== [4/4] Aplicando propietario y permisos estrictos ==="
chown -R www-data:www-data "$WP_DIR"
find "$WP_DIR" -type d -exec chmod 755 {} \;
find "$WP_DIR" -type f -exec chmod 644 {} \;
chmod 640 "${WP_DIR}/wp-config.php"

