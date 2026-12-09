# Respaldos y paquetes (fase 03)

## Requisitos y alcance
Esta implementación escribe respaldos SQL de bases explícitamente seleccionadas, no restaura bases ni toca grabaciones. Ejecutar en el host físico Windows que contiene la instancia SQL independiente, incluso si no es A. No se admite clúster, HADR habilitado, TDE ni carpetas de red en esta fase. Se mantiene autenticación integrada y TLS válido. El operador confirma instancia y bases reales de XProtect, incluida Surveillance si corresponde; no se seleccionan por nombre automáticamente.

Antes de ejecutar: crear carpeta local con ACL restrictivas, dar acceso necesario al servicio SQL y al operador, comprobar espacio para respaldos completos y capacidad de I/O, programar ventana, detener cambios administrativos de configuración (no detener servicios), y disponer de perfil de origen. La herramienta no modifica ACL ni garantiza suficiente espacio. Mantener la contraseña de configuración, licencia, certificados/llaves y cualquier complemento en un proceso seguro independiente. No exportar secretos a GitHub.

## Procedimiento
1. En Management Client de A, File > Backup Configuration, exportar .cnf y esperar confirmación de éxito. Consultar procedimiento de la versión instalada. Copiar por canal seguro al SQL host. No guardar contraseña en el paquete.
2. Abrir la herramienta, opción 5. Indicar perfil de origen, endpoint SQL, bases de datos exactas, .cnf y carpeta existente.
3. Revisar SQL detectado, selección y capacidad. Escribir RESPALDAR para autorizar. Los respaldos se ejecutan uno a uno, con COPY_ONLY, CHECKSUM, STOP_ON_ERROR, sin INIT/FORMAT. SQL verifica encabezado y VERIFYONLY con checksum. El servicio SQL debe tener permiso de escritura en la carpeta recién creada.
4. Transferir carpeta completa por medio seguro; conservar original inmutable. Opción 6 verifica nombres, tamaños y SHA-256, sin SQL ni escritura de bases.
5. Validar una restauración en laboratorio aislado, DBCC CHECKDB y configuración con el procedimiento oficial XProtect. Registrar aceptación por separado. La fase 04 incorpora el ensayo SQL aislado (opción 8); la validación funcional XProtect permanece manual y pendiente de laboratorio.

## Formato
Carpeta plana: origin-profile.json, configuration.cnf, database-0001.bak (y sucesivos), manifest.json. No es un instalador ni un paquete firmado o cifrado. El .cnf es aportado por el operador, no interpretado ni validado semánticamente. Los hashes no autentican el origen; comparar mediante canal confiable. La verificación SQL no equivale a restauración real. No existe consistencia atómica entre .cnf y varios respaldos SQL. Un error conserva evidencias; no reutilizar carpetas incompletas ni las que fallen verificación. Nunca publicar respaldos o perfiles.

## Referencias oficiales
- [BACKUP SQL Server](https://learn.microsoft.com/en-us/sql/t-sql/statements/backup-transact-sql)
- [RESTORE HEADERONLY](https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-headeronly-transact-sql)
- [RESTORE VERIFYONLY](https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-verifyonly-transact-sql)
- [Milestone Backup Configuration](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/back-up-system-configuration-manually)
- [Milestone Moving the management server](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/moving-the-management-server)

Los enlaces no constituyen una matriz de compatibilidad. Probar con la edición/build real de 2024 R2 y versiones objetivo antes de producción.
