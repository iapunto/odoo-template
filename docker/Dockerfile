# Imagen base oficial de Odoo
ARG ODOO_VERSION=19.0
FROM odoo:${ODOO_VERSION}

USER root

# Instalar git y dependencias Python adicionales
# --break-system-packages requerido para Python 3.12+ (PEP 668)
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    && rm -rf /var/lib/apt/lists/* \
    && pip3 install --no-cache-dir --break-system-packages \
    openpyxl \
    xlrd \
    pandas \
    Pillow \
    && mkdir -p /var/log/odoo

# Copiar entrypoint personalizado
COPY ./docker/entrypoint.sh /entrypoint.sh

# Dar permisos
RUN chmod +x /entrypoint.sh \
    && chown -R odoo:odoo /mnt/extra-addons /var/log/odoo

# Cambiar a usuario odoo (seguridad)
USER odoo

# Punto de entrada
ENTRYPOINT ["/entrypoint.sh"]

# Comando por defecto
CMD ["odoo"]
