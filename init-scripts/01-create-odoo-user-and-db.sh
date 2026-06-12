#!/bin/bash
set -e

# Esperar a que PostgreSQL esté listo
echo "Waiting for PostgreSQL to be ready..."
sleep 5

echo "PostgreSQL is ready. Current user: $POSTGRES_USER, DB: $POSTGRES_DB"
echo "Debug: ODOO_PG_USER=$ODOO_PG_USER"
echo "Debug: ODOO_PG_PASSWORD_FILE=$ODOO_PG_PASSWORD_FILE"
echo "Debug: ODOO_PG_DBNAME=$ODOO_PG_DBNAME"

# Leer password del archivo secret si existe
if [ -f "$ODOO_PG_PASSWORD_FILE" ]; then
  ODOO_PG_PASSWORD=$(cat "$ODOO_PG_PASSWORD_FILE")
  echo "Debug: Password leído del archivo secret"
else
  echo "Debug: Archivo secret no encontrado, usando variable ODOO_PG_PASSWORD"
fi

echo "PostgreSQL is ready. Creating Odoo user and database..."

# Conectarse a la base de datos por defecto (template1) para crear el usuario
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "template1" <<EOSQL
  -- Verificar si el usuario ya existe
  DO \$\$
  BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '$ODOO_PG_USER') THEN
      CREATE USER "$ODOO_PG_USER" WITH PASSWORD '$ODOO_PG_PASSWORD';
      ALTER USER "$ODOO_PG_USER" WITH SUPERUSER;
      RAISE NOTICE 'User $ODOO_PG_USER created';
    ELSE
      RAISE NOTICE 'User $ODOO_PG_USER already exists';
    END IF;
  END
  \$\$;

  -- Crear la base de datos si no existe
  SELECT 'CREATE DATABASE "$ODOO_PG_DBNAME"'
  WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$ODOO_PG_DBNAME')\gexec
EOSQL

# Ahora conceder privilegios en la base de datos recién creada
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$ODOO_PG_DBNAME" <<EOSQL
  GRANT ALL ON SCHEMA public TO "$ODOO_PG_USER";
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO "$ODOO_PG_USER";
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO "$ODOO_PG_USER";
  ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON FUNCTIONS TO "$ODOO_PG_USER";
EOSQL

echo "Odoo user and database created successfully!"
