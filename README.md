# Despliegue Automatizado de WordPress con Pila LEMP, HTTPS y Auditoría de Seguridad

## 1. Índice

* [2. Introducción](#2-introducción)
* [3. Explicación paso a paso de cada script y configuración](#3-explicación-paso-a-paso-de-cada-script-y-configuración)
  * [3.1. Definición de la infraestructura (`Vagrantfile` y `.env`)](#31-definición-de-la-infraestructura-vagrantfile-y-env)
  * [3.2. Aprovisionamiento de la pila LEMP (`provision/lemp.sh`)](#32-aprovisionamiento-de-la-pila-lemp-provisionlempsh)
  * [3.3. Despliegue automatizado de WordPress (`provision/wordpress.sh`)](#33-despliegue-automatizado-de-wordpress-provisionwordpresssh)
  * [3.4. Configuración de certificado y HTTPS (`provision/https.sh`)](#34-configuración-de-certificado-y-https-provisionhttpssh)
  * [3.5. Refuerzo de seguridad y hardening (`provision/security.sh`)](#35-refuerzo-de-seguridad-y-hardening-provisionsecuritysh)
* [4. Informe de auditoría con WPScan](#4-informe-de-auditoría-con-wpscan)
* [5. Problemas encontrados y cómo se resolvieron](#5-problemas-encontrados-y-cómo-se-resolvieron)

---

## 2. Introducción

En este proyecto se lleva a cabo el despliegue completamente automatizado y desatendido del sistema de gestión de contenidos (CMS) **WordPress** sobre una pila **LEMP** (**Linux**, **Nginx**, **PHP-FPM** y **MariaDB**). El objetivo principal es evitar cualquier configuración manual tras el arranque, logrando que la ejecución de un único comando (`vagrant up`) construya la infraestructura, instale los servicios, configure el cifrado mediante **HTTPS con soporte HTTP/2** y aplique medidas de endurecimiento (*hardening*) verificadas mediante auditoría de vulnerabilidades.

### Infraestructura desplegada

* **Virtualización y sistema operativo:** Una única máquina virtual **Debian 12 (Bookworm)** basada en la imagen oficial `debian/bookworm64`, gestionada con **Vagrant** sobre el proveedor **VirtualBox** con el nombre identificador `lempFranciscoRocha`, dotada de 2 núcleos de CPU y 2048 MB de memoria RAM.
* **Redirección de puertos:** Se configura el reenvío de puertos desde la máquina anfitriona hacia la máquina invitada mapeando el puerto `8080` al `80` (tráfico HTTP) y el puerto `8443` al `443` (tráfico seguro HTTPS).
* **Arquitectura de servicios:**
  * **Servidor web y proxy FastCGI:** **Nginx** configurado con soporte para protocolo **HTTP/2**, redirección permanente de tráfico no cifrado hacia HTTPS (`:8443`), certificado autofirmado con extensión **SAN** (*Subject Alternative Name*) para `localhost` y límite de subida ampliado a `64 MB`.
  * **Intérprete PHP:** **PHP-FPM 8.2** con todas las extensiones requeridas por el núcleo de WordPress (`mysql`, `curl`, `gd`, `mbstring`, `xml`, `xmlrpc`, `soap`, `intl` y `zip`), límites de carga ajustados a `64 MB` y mitigación de ejecución arbitraria (`cgi.fix_pathinfo=0`).
  * **Base de datos aislada:** **MariaDB** vinculada exclusivamente a la interfaz local (`127.0.0.1`) para impedir conexiones externas, alojando la base de datos `wordpress` con un usuario dedicado cuyos privilegios se restringen únicamente a dicha base de datos.
* **Gestión de secretos:** Todas las credenciales, nombres de usuario y parámetros de configuración se desacoplan del código fuente mediante un fichero externo `.env` (excluido del control de versiones en `.gitignore`), adjuntando una plantilla `.env.example` en el repositorio.

### Guía rápida de despliegue

1. Clonar el repositorio y acceder al directorio del proyecto.
2. Copiar la plantilla de variables de entorno (`cp .env.example .env`) y establecer las credenciales deseadas.
3. Ejecutar `vagrant up` para iniciar la máquina y ejecutar secuencialmente los scripts de aprovisionamiento.
4. Acceder desde el navegador a `http://localhost:8080` (redirigirá automáticamente a `https://localhost:8443`).

### Screencast 

En el siguiente vídeo se muestra la verificación completa del entorno desplegado siguiendo el orden exigido (estado de la VM, servicios LEMP, redirección HTTPS, certificado SAN, protocolo HTTP/2, roles de usuario, medidas de hardening, comparativa WPScan y subida de medios superiores a 2 MB):

https://github.com/user-attachments/assets/a62262b9-7360-4bc7-93b8-baf9c3d2593a

---

## 3. Explicación paso a paso de cada script y configuración

### 3.1. Definición de la infraestructura (`Vagrantfile` y `.env`)

El fichero `Vagrantfile` define la máquina virtual Debian 12, lee de forma nativa los pares clave-valor del archivo `.env` sin depender de gemas externas y los inyecta como variables de entorno en cada script de aprovisionamiento. Por motivos de seguridad, el archivo `.env` con las credenciales reales se excluye mediante `.gitignore`, publicándose únicamente `.env.example`.

```ruby
# -*- mode: ruby -*-
# vi: set ft=ruby :

# Lectura manual del archivo .env para cargar credenciales y parámetros en un diccionario Ruby
env_vars = {}
if File.exist?(".env")
  File.readlines(".env").each do |line|
    line = line.strip
    # Ignora líneas vacías y comentarios
    next if line.empty? || line.start_with?("#")
    key, val = line.split("=", 2)
    # Elimina comillas simples o dobles alrededor del valor
    env_vars[key.strip] = val.strip.gsub(/\A['"]|['"]\z/, "") if key && val
  end
end

# Establece el nombre de la máquina virtual a partir del .env o usa un valor por defecto
vm_name = env_vars["VM_NAME"] || "lempFranciscoRocha"

Vagrant.configure("2") do |config|
  # Selecciona la imagen oficial de Debian 12 (Bookworm)
  config.vm.box = "debian/bookworm64"
  config.vm.hostname = vm_name

  # Mapea los puertos HTTP (8080 -> 80) y HTTPS (8443 -> 443) entre anfitrión e invitada
  config.vm.network "forwarded_port", guest: 80, host: 8080
  config.vm.network "forwarded_port", guest: 443, host: 8443

  # Asigna recursos de hardware en VirtualBox (2 GB RAM y 2 vCPUs)
  config.vm.provider "virtualbox" do |vb|
    vb.name = vm_name
    vb.memory = "2048"
    vb.cpus = 2
  end

  # Ejecuta secuencialmente los scripts de aprovisionamiento inyectando las variables del .env
  config.vm.provision "shell", path: "provision/lemp.sh", env: env_vars
  config.vm.provision "shell", path: "provision/wordpress.sh", env: env_vars
  config.vm.provision "shell", path: "provision/https.sh", env: env_vars
  config.vm.provision "shell", path: "provision/security.sh", env: env_vars
end
```

---

### 3.2. Aprovisionamiento de la pila LEMP (`provision/lemp.sh`)

Este script instala los tres pilares del entorno (**Nginx**, **PHP-FPM 8.2** y **MariaDB**), ajusta los límites de subida de ficheros a `64 MB`, blinda el acceso a la base de datos restringiéndola a `127.0.0.1` y configura el bloque de servidor inicial en Nginx.

```bash
#!/usr/bin/env bash
# Detiene la ejecución inmediatamente si algún comando devuelve error o si hay variables sin definir
set -euo pipefail
# Evita cuadros de diálogo interactivos durante la instalación de paquetes APT
export DEBIAN_FRONTEND=noninteractive

echo "=== [1/4] Instalando pila LEMP (Nginx, PHP-FPM, MariaDB) ==="
# Actualiza el índice de repositorios e instala Nginx, MariaDB, PHP-FPM y todas las extensiones de WordPress
apt-get update -y
apt-get install -y nginx mariadb-server \
    php-fpm php-mysql php-curl php-gd php-mbstring \
    php-xml php-xmlrpc php-soap php-intl php-zip unzip curl

# Detecta dinámicamente la versión menor de PHP instalada (8.2 en Debian 12)
PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')

echo "=== [2/4] Configurando PHP-FPM (64MB upload y seguridad cgi.fix_pathinfo) ==="
PHP_INI="/etc/php/${PHP_VER}/fpm/php.ini"
# Amplía el tamaño máximo de subida de archivos y peticiones POST a 64 MB
sed -i 's/^upload_max_filesize.*/upload_max_filesize = 64M/' "$PHP_INI"
sed -i 's/^post_max_size.*/post_max_size = 64M/' "$PHP_INI"
# Asigna 256 MB de memoria límite por proceso PHP
sed -i 's/^memory_limit.*/memory_limit = 256M/' "$PHP_INI"
# Desactiva cgi.fix_pathinfo para evitar ejecución de código arbitrario mediante rutas manipuladas
sed -i 's/^;cgi.fix_pathinfo=1/cgi.fix_pathinfo=0/' "$PHP_INI"

echo "=== [3/4] Configurando MariaDB (solo acceso local) ==="
MARIADB_CONF="/etc/mysql/mariadb.conf.d/50-server.cnf"
# Vincula MariaDB exclusivamente a la interfaz loopback (127.0.0.1)
sed -i 's/^bind-address.*/bind-address = 127.0.0.1/' "$MARIADB_CONF"

# Habilita e inicia el servicio de base de datos
systemctl enable --now mariadb

# Crea la base de datos 'wordpress' y el usuario dedicado con privilegios exclusivos sobre ella
mariadb -e "CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
mariadb -e "CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';"
mariadb -e "GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';"
mariadb -e "FLUSH PRIVILEGES;"

echo "=== [4/4] Configurando Nginx inicial ==="
# Crea el directorio raíz del sitio y asigna la propiedad al usuario web www-data
mkdir -p /var/www/wordpress
chown -R www-data:www-data /var/www/wordpress

# Establece el límite máximo del cuerpo de petición en Nginx a 64 MB
if ! grep -q "client_max_body_size" /etc/nginx/nginx.conf; then
    sed -i '/http {/a \    client_max_body_size 64M;' /etc/nginx/nginx.conf
fi

# Genera el VirtualHost inicial de Nginx procesando PHP a través del socket Unix de PHP-FPM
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

# Desactiva el sitio por defecto, habilita el de WordPress y reinicia los servicios
rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress

nginx -t
systemctl restart "php${PHP_VER}-fpm"
systemctl restart nginx
```

![Verificación de servicios LEMP activos y escucha local](image/servicios_lemp.png)

---

### 3.3. Despliegue automatizado de WordPress (`provision/wordpress.sh`)

Este script instala la herramienta oficial **WP-CLI**, descarga el núcleo de WordPress, crea el fichero `wp-config.php`, ejecuta la instalación desatendida en español, configura los ajustes regionales y enlaces permanentes, instala el tema y los plugins, genera los usuarios con distintos roles, publica el contenido inicial y aplica permisos estrictos en el sistema de archivos.

```bash
#!/usr/bin/env bash
set -euo pipefail

echo "=== [1/4] Instalando WP-CLI ==="
# Descarga el binario PHAR oficial de WP-CLI v3.0.1 si no está instalado previamente
if [ ! -f /usr/local/bin/wp ]; then
    DOMINIO="github.com"
    RUTA="wp-cli/wp-cli/releases/download/v3.0.1/wp-cli-3.0.1.phar"
    curl -fsSL "https://${DOMINIO}/${RUTA}" -o wp-cli.phar
    chmod +x wp-cli.phar
    mv wp-cli.phar /usr/local/bin/wp
fi

WP_DIR="/var/www/wordpress"
# Función auxiliar para ejecutar comandos WP-CLI siempre bajo el usuario sin privilegios www-data
wp_exec() {
    sudo -u www-data wp --path="$WP_DIR" "$@"
}

echo "=== [2/4] Descargando e instalando WordPress en español ==="
if [ ! -f "${WP_DIR}/wp-config.php" ]; then
    # Descarga los archivos base de WordPress y genera wp-config.php conectando a 127.0.0.1
    wp_exec core download --force
    wp_exec config create \
        --dbname="${DB_NAME}" \
        --dbuser="${DB_USER}" \
        --dbpass="${DB_PASSWORD}" \
        --dbhost="127.0.0.1"

    # Ejecuta la instalación inicial sin utilizar el usuario 'admin'
    wp_exec core install \
        --url="${WP_URL}" \
        --title="${SITE_TITLE}" \
        --admin_user="${WP_ADMIN_USER}" \
        --admin_password="${WP_ADMIN_PASSWORD}" \
        --admin_email="${WP_ADMIN_EMAIL}" \
        --skip-email

    # Descarga y activa el paquete de idioma español de España (es_ES)
    wp_exec language core install es_ES --activate
fi

echo "=== [3/4] Configurando ajustes, tema, plugins, usuarios y contenido ==="
# Establece la zona horaria de Madrid, la descripción del sitio y enlaces permanentes amigables
wp_exec option update timezone_string "Europe/Madrid"
wp_exec option update blogdescription "Despliegue LEMP automatizado con Vagrant y WP-CLI"
wp_exec rewrite structure '/%postname%/' --hard

# Instala y activa el tema Astra (distinto al tema por defecto) y dos plugins compatibles con PHP 8.2
wp_exec theme install astra --activate
wp_exec plugin install classic-editor wp-super-cache --activate

# Crea los tres usuarios adicionales con roles de editor, autor y colaborador
wp_exec user create "${WP_EDITOR_USER}" "${WP_EDITOR_EMAIL}" --role=editor --user_pass="${WP_EDITOR_PASS}" || true
wp_exec user create "${WP_AUTHOR_USER}" "${WP_AUTHOR_EMAIL}" --role=author --user_pass="${WP_AUTHOR_PASS}" || true
wp_exec user create "${WP_CONTRIBUTOR_USER}" "${WP_CONTRIBUTOR_EMAIL}" --role=contributor --user_pass="${WP_CONTRIBUTOR_PASS}" || true

# Publica una página estática y dos entradas iniciales en el blog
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
# Asigna propiedad a www-data y aplica 755 a directorios, 644 a ficheros y 640 a wp-config.php
chown -R www-data:www-data "$WP_DIR"
find "$WP_DIR" -type d -exec chmod 755 {} \;
find "$WP_DIR" -type f -exec chmod 644 {} \;
chmod 640 "${WP_DIR}/wp-config.php"

---
```
![Pagina funcionando](image/wordpress_portada.png)
### 3.4. Configuración de certificado y HTTPS (`provision/https.sh`)

Este script genera mediante OpenSSL un certificado autofirmado X.509 con extensión **SAN** (*Subject Alternative Name*) válido para `DNS:localhost` e `IP:127.0.0.1`, configura la redirección permanente desde HTTP (`8080`) hacia HTTPS (`8443`), habilita el protocolo **HTTP/2** en Nginx y actualiza las direcciones de WordPress para evitar advertencias de contenido mixto.

```bash
#!/usr/bin/env bash
set -euo pipefail

PHP_VER=\$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
SSL_DIR="/etc/nginx/ssl"
mkdir -p "\$SSL_DIR"

echo "=== [1/3] Generando certificado autofirmado con SAN para localhost ==="
# Genera clave privada RSA de 2048 bits y certificado válido por 365 días con extensión SAN
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout "\${SSL_DIR}/wordpress.key" \
    -out "\${SSL_DIR}/wordpress.crt" \
    -subj "/C=ES/ST=Andalucia/L=Almeria/O=IAW/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"

# Protege la clave privada restringiendo lectura únicamente al usuario root
chmod 600 "\${SSL_DIR}/wordpress.key"

echo "=== [2/3] Configurando Nginx con redirección HTTP->HTTPS (:8443) y HTTP/2 ==="
cat <<EOF > /etc/nginx/sites-available/wordpress
# Bloque HTTP: Redirección 301 permanente manteniendo el puerto mapeado 8443 del anfitrión
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name localhost;

    return 301 https://\$host:8443\$request_uri;
}

# Bloque HTTPS: Cifrado TLS 1.2/1.3 y protocolo HTTP/2 activo
server {
    listen 443 ssl http2 default_server;
    listen [::]:443 ssl http2 default_server;
    server_name localhost;

    root /var/www/wordpress;
    index index.php index.html;

    ssl_certificate \${SSL_DIR}/wordpress.crt;
    ssl_certificate_key \${SSL_DIR}/wordpress.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers HIGH:!aNULL:!MD5;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php\${PHP_VER}-fpm.sock;
        # Informa a PHP-FPM que la conexión original se realizó sobre HTTPS
        fastcgi_param HTTPS on;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

echo "=== [3/3] Asegurando URLs HTTPS y evitando contenido mixto en WordPress ==="
WP_DIR="/var/www/wordpress"
# Actualiza las opciones home y siteurl en la base de datos hacia HTTPS
sudo -u www-data wp --path="\$WP_DIR" option update home "https://localhost:8443"
sudo -u www-data wp --path="\$WP_DIR" option update siteurl "https://localhost:8443"
# Fuerza el uso de SSL en el panel de administración
sudo -u www-data wp --path="\$WP_DIR" config set FORCE_SSL_ADMIN true --raw

# Asegura que WordPress reconozca HTTPS detrás del reenvío de puertos de VirtualBox
if ! grep -q "HTTP_X_FORWARDED_PROTO" "\${WP_DIR}/wp-config.php"; then
    sed -i "/\/\* That's all, stop editing/i \$_SERVER['HTTPS'] = 'on';" "\${WP_DIR}/wp-config.php"
fi

# Mantiene permisos estrictos sobre el archivo de configuración
chmod 640 "\${WP_DIR}/wp-config.php"

# Valida sintaxis y recarga Nginx
nginx -t
systemctl reload nginx
```

![Verificación de certificado SAN y protocolo HTTP/2](image/https_http2.png)

---

### 3.5. Refuerzo de seguridad y hardening (`provision/security.sh`)

Este script aplica el endurecimiento integral del servidor y de la aplicación tras la auditoría inicial: oculta las versiones de Nginx, PHP y WordPress, instala protección contra ataques de fuerza bruta en el acceso, desactiva la edición de archivos desde el panel, elimina ficheros informativos innecesarios, añade cabeceras de seguridad HTTP y bloquea tanto `xmlrpc.php` como la enumeración de usuarios.

```bash
#!/usr/bin/env bash
set -euo pipefail

PHP_VER=\$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
WP_DIR="/var/www/wordpress"

echo "=== [1/4] Ocultando versión de Nginx y PHP ==="
# Evita que Nginx envíe su número de versión en la cabecera Server y páginas de error
sed -i 's/# server_tokens off;/server_tokens off;/' /etc/nginx/nginx.conf
# Elimina la cabecera X-Powered-By de las respuestas de PHP
sed -i 's/^expose_php.*/expose_php = Off/' "/etc/php/\${PHP_VER}/fpm/php.ini"

echo "=== [2/4] Prohibiendo edición de temas/plugins y ocultando versión de WP ==="
# Instala y activa el plugin de bloqueo temporal tras intentos fallidos de inicio de sesión
sudo -u www-data wp --path="\$WP_DIR" plugin install limit-login-attempts-reloaded --activate
# Deshabilita el editor interno de código de temas y plugins desde wp-admin
sudo -u www-data wp --path="\$WP_DIR" config set DISALLOW_FILE_EDIT true --raw

# Añade filtros al tema activo (Astra) para eliminar meta generator y desactivar el sitemap de usuarios
THEME_FUNCTIONS="\${WP_DIR}/wp-content/themes/astra/functions.php"
if [ -f "\(THEME_FUNCTIONS" ] && ! grep -q "wp_generator" "\)THEME_FUNCTIONS"; then
    cat <<'EOF' >> "\$THEME_FUNCTIONS"

// Ocultar versión de WordPress en cabeceras HTML y feeds RSS
remove_action('wp_head', 'wp_generator');
add_filter('the_generator', '__return_empty_string');

// Desactivar el sitemap XML de usuarios para evitar enumeración
add_filter('wp_sitemaps_add_provider', function(provider, name) {
    return (name === 'users') ? false : provider;
}, 10, 2);
EOF
    chown www-data:www-data "\$THEME_FUNCTIONS"
    chmod 644 "\$THEME_FUNCTIONS"
fi

echo "=== [3/4] Eliminando ficheros informativos innecesarios ==="
# Borra ficheros que exponen la versión exacta o plantillas de configuración
rm -f "\${WP_DIR}/readme.html"
rm -f "\${WP_DIR}/license.txt"
rm -f "\${WP_DIR}/wp-config-sample.php"

echo "=== [4/4] Bloqueando xmlrpc.php y cabeceras de seguridad en Nginx ==="
cat <<EOF > /etc/nginx/snippets/wp-security.conf
# Cabeceras HTTP contra clickjacking, MIME-sniffing y fuga de Referer
add_header X-Frame-Options "SAMEORIGIN" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;

# Bloqueo total de la interfaz XML-RPC
location = /xmlrpc.php {
    deny all;
    access_log off;
    log_not_found off;
}

# Impide la ejecución de scripts PHP subidos al directorio de medios
location ~* /wp-content/uploads/.*\.php\$ {
    deny all;
}

# Bloquea la enumeración de usuarios por parámetro ?author=N y vía API REST
if (\$args ~* "^author=\d+") {
    return 403;
}

location ~* ^/wp-json/wp/v2/users {
    deny all;
}
EOF

# Incluye el snippet de seguridad dentro del bloque servidor HTTPS de Nginx
if ! grep -q "snippets/wp-security.conf" /etc/nginx/sites-available/wordpress; then
    sed -i '/ssl_ciphers HIGH:!aNULL:!MD5;/a \    include snippets/wp-security.conf;' /etc/nginx/sites-available/wordpress
fi

# Reafirma los permisos restrictivos de wp-config.php y reinicia servicios
chmod 640 "\${WP_DIR}/wp-config.php"
nginx -t
systemctl restart "php\${PHP_VER}-fpm"
systemctl reload nginx
```

---

## 4. Informe de auditoría con WPScan

Para evaluar la superficie de exposición del sitio antes y después del endurecimiento, se lanzó la herramienta **WPScan v3.8.28** desde la máquina anfitriona enumerando usuarios, plugins y temas (`wpscan --url https://localhost:8443 --disable-tls-checks --enumerate u,vp,vt`).

### 4.1. Tabla comparativa de hallazgos y mitigación

| Hallazgo detectado | Nivel de riesgo | Medida de mitigación aplicada | Resultado tras el refuerzo |
| :--- | :---: | :--- | :--- |
| **Exposición de versión del servidor web** (`server: nginx/1.22.1`) y cabecera `X-Powered-By` de PHP | Bajo / Medio | Activación de `server_tokens off;` en `/etc/nginx/nginx.conf` y `expose_php = Off` en `php.ini`. | La respuesta HTTP muestra únicamente `server: nginx` sin revelar la versión exacta del software. |
| **Interfaz XML-RPC habilitada** (`https://localhost:8443/xmlrpc.php`) | Alto | Bloqueo explícito de la ruta mediante `location = /xmlrpc.php { deny all; }` en Nginx. | Devuelve código `403 Forbidden` y desaparece por completo como vector de fuerza bruta o *pingback DDoS*. |
| **Fichero `readme.html` accesible públicamente** (`https://localhost:8443/readme.html`) | Medio | Eliminación física de `readme.html`, `license.txt` y `wp-config-sample.php` en `security.sh`. | Devuelve `404 Not Found`; WPScan ya no puede extraer información de los archivos estáticos. |
| **Versión de WordPress expuesta en feeds RSS** (`<generator>https://wordpress.org</generator>`) | Medio | Eliminación de la acción `wp_generator` y filtrado de `the_generator` en `functions.php`. | La etiqueta `<generator>` desaparece tanto del código fuente HTML como de los canales RSS. |
| **Enumeración completa de usuarios** (`frocha_admin`, `francisco_autor_wp`, `francisco_editor_wp`, `francisco_colaborador_wp`) vía `/?author=N`, API REST y Sitemap XML | Medio | Bloqueo en Nginx de consultas `?author=\d+` y `/wp-json/wp/v2/users`, más desactivación del proveedor `users` en `wp_sitemaps_add_provider`. | Se bloquea la enumeración de las cuentas de editor, autor y colaborador (solo se detecta el autor visible en entradas públicas). |
| **Ausencia de límite de intentos de inicio de sesión y editor interno activo** | Alto | Instalación de `limit-login-attempts-reloaded` y definición de `DISALLOW_FILE_EDIT` a `true` en `wp-config.php`. | Protección activa frente a ataques de fuerza bruta en `wp-login.php` y eliminación del editor de código en `wp-admin`. |

![Comparativa de auditoría WPScan antes y después](image/wpscan_auditoria.png)

---

## 5. Problemas encontrados y cómo se resolvieron

Durante el desarrollo, automatización y validación del proyecto surgieron diversos incidentes técnicos que fueron diagnosticados y resueltos de forma reproducible dentro de los scripts:

1. **Conflicto de puertos por reutilización del entorno Vagrant:**
   * *Problema:* Al lanzar `vagrant up` en un directorio donde existía previamente el estado `.vagrant/` de una infraestructura anterior con Apache2, Vagrant reutilizó la máquina antigua y Nginx no pudo iniciarse porque el puerto `80` ya estaba ocupado.
   * *Solución:* Se destruyó por completo la instancia previa mediante `vagrant destroy -f` y se separó el proyecto en un directorio limpio antes de levantar `lempFranciscoRocha` desde cero.

2. **Fallo al descargar el paquete de idioma `es_ES` directamente en `wp core download`:**
   * *Problema:* Al ejecutar `wp core download --locale=es_ES` en `provision/wordpress.sh`, WP-CLI devolvió el error `Error: The requested locale (es_ES) was not found` al intentar resolver directamente el paquete localizado.
   * *Solución:* Se dividió el proceso en dos fases: primero se descargó e instaló el núcleo base (`wp core download --force` y `wp core install`) y a continuación se instaló y activó el paquete de idioma mediante `wp language core install es_ES --activate`.

3. **Incompatibilidad de versión de PHP con el plugin `contact-form-7`:**
   * *Problema:* Debian 12 instala por defecto **PHP 8.2**, mientras que la versión actual de `contact-form-7` exige como mínimo **PHP 8.3**, provocando que `wp plugin install` abortara el aprovisionamiento.
   * *Solución:* Se sustituyó dicho plugin por `classic-editor` junto con `wp-super-cache` en `wordpress.sh` (ambos plenamente compatibles con PHP 8.2), manteniendo `limit-login-attempts-reloaded` en la fase de endurecimiento (`security.sh`).

4. **Error de creación de usuarios en WordPress por correos electrónicos duplicados:**
   * *Problema:* Al definir inicialmente la misma dirección de correo electrónico para el administrador, editor, autor y colaborador en el archivo `.env`, WP-CLI rechazó la creación de las cuentas secundarias porque WordPress exige correos únicos por usuario.
   * *Solución:* Se asignaron direcciones de correo electrónico diferenciadas (`editor@localhost.local`, `autor@localhost.local` y `colaborador@localhost.local`) y contraseñas independientes para cada rol en el fichero `.env`.

5. **Expansión prematura de variables Bash dentro de bloques `cat <<EOF` en Nginx:**
   * *Problema:* Al generar el fichero `/etc/nginx/snippets/wp-security.conf` desde `security.sh` mediante un bloque *heredoc* sin comillas (`cat <<EOF`), Bash interpretaba la variable interna de Nginx `$args` como vacía, invalidando la sintaxis de configuración.
   * *Solución:* Se escapó explícitamente el carácter dólar (`\$args`) dentro del script para que Nginx recibiera la directiva literal `if ($args ~* "^author=\d+")` sin errores de sintaxis.

6. **Redirección HTTPS manteniendo el puerto mapeado del anfitrión (`8443`):**
   * *Problema:* Una redirección estándar `return 301 https://$host$request_uri;` redirige hacia el puerto `443` estándar, perdiendo el mapeo de VirtualBox hacia el puerto `8443` en la máquina anfitriona.
   * *Solución:* Se configuró la redirección explícita `return 301 https://$host:8443$request_uri;` en el bloque HTTP de Nginx y se estableció `$_SERVER['HTTPS'] = 'on';` en `wp-config.php` para evitar bucles de redirección y contenido mixto.
