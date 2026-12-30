ARG PHP_VERSION=8.6
# PIE publishes only amd64 and arm64; its portable PHP archive also runs on arm/v7
FROM --platform=$BUILDPLATFORM ghcr.io/php/pie:bin AS pie

FROM php:${PHP_VERSION}-fpm-alpine3.24

# PHP_CPPFLAGS are used by the docker-php-ext-* scripts
ARG PHP_CPPFLAGS="$PHP_CPPFLAGS"

SHELL ["/bin/ash", "-o", "pipefail", "-c"]

# Install Nginx & PHP packages and extensions
# If a package is not pinned, it's due to transient version needs per PHP version used
# hadolint ignore=DL3018
RUN --mount=type=bind,from=pie,source=/pie,target=/usr/local/bin/pie \
    apk add --no-cache --update \
    # Install nginx to serve the application
    nginx~=1 \
    # Install supervisor to run processes
    supervisor~=4 \
    # Install Laravel dependencies
    icu-dev \
    # Install JS dependencies
    nodejs~=24 \
    npm \
    # Install mail server
    msmtp~=1 \
    # Install gd for image functionality
    freetype~=2 \
    freetype-dev~=2 \
    libjpeg-turbo~=3 \
    libjpeg-turbo-dev~=3 \
    libpng~=1 \
    libpng-dev~=1 \
    libwebp~=1 \
    libwebpdemux~=1 \
    libwebpmux~=1 \
    libwebp-dev~=1 \
    # Install mbstring dependencies
    oniguruma~=6 \
    oniguruma-dev~=6 \
    # Install zip for csv functionality
    libzip~=1 \
    libzip-dev~=1 \
    zip~=3 \
    zlib~=1 \
    zlib-dev~=1 \
    # Install Redis
    autoconf \
    g++ \
    gcc \
    libc-dev \
    make \
    && pie install --no-cache phpredis/phpredis \
    # Configure image library
    && docker-php-ext-configure gd \
        --with-jpeg \
        --with-webp \
        --with-freetype \
    # Configure PHP extensions for use in Docker
    && docker-php-ext-install \
        bcmath \
        gd \
        intl \
        pcntl \
        pdo_mysql \
        zip \
    # OPcache comes bundled with PHP 8.5 and later, only install it for earlier versions
    && if [ "$(php -r 'echo version_compare(PHP_VERSION, \"8.5\", \"<\") ? 1 : 0;')" -eq 1 ]; then \
        docker-php-ext-install opcache; \
    fi \
    # mbstring is not bundled with PHP 8.6 and later
    && if ! php -m | grep -ix mbstring > /dev/null; then \
        docker-php-ext-install mbstring; \
    fi \
    # Remove dev packages once we're done using them
    && apk del \
        autoconf \
        freetype-dev \
        g++ \
        gcc \
        icu-dev \
        libc-dev \
        libjpeg-turbo-dev \
        libpng-dev \
        libwebp-dev \
        libzip-dev \
        make \
        oniguruma-dev \
        zlib-dev \
    # Cleanup apk add
    && rm -rf /var/cache/apk/* /tmp/* /root/.pie \
    # Setup directories and permissions
    && mkdir -p /var/run/nginx /var/run/php-fpm \
    && chown -R www-data:www-data /var/run/nginx /var/run/php-fpm /var/lib/nginx /var/log/nginx \
    # Fix Nginx configuration
    && sed -i 's|ssl_protocols TLSv1.1|ssl_protocols|' /etc/nginx/nginx.conf \
    && sed -i 's|user nginx;|#user www-data;|' /etc/nginx/nginx.conf \
    # Setup supervisord log
    && touch /var/log/supervisord.log \
    && chown www-data:www-data /var/log/supervisord.log \
    # Enable Nginx stdout/stderr logging so Docker can see them
    && ln -sf /dev/stdout /var/log/nginx/access.log \
    && ln -sf /dev/stderr /var/log/nginx/error.log \
    # Setup msmtp log
    && touch /var/log/msmtp.log \
    && chown www-data:www-data /var/log/msmtp.log \
    # Install the latest version of Composer
    && curl -sS https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer

COPY config/nginx.conf /etc/nginx/http.d/default.conf
COPY config/php-fpm.conf /usr/local/etc/php-fpm.d/zz-docker.conf
COPY config/opcache.ini /usr/local/etc/php/conf.d/php-opocache-cfg.ini
COPY config/supervisord.conf /etc/supervisord.conf
COPY config/msmtp.ini /usr/local/etc/php/conf.d/php-msmtp-cfg.ini
COPY config/msmtprc /etc/msmtprc
COPY --chown=www-data:www-data src/ /var/www/html/public

WORKDIR /var/www/html

EXPOSE 80 443

# 82 is the UID and GID for the www-data user in this image
USER 82:82

ENTRYPOINT ["supervisord", "-c", "/etc/supervisord.conf"]
