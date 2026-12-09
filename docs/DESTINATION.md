# Preparación del destino y ensayo de restauración (fase 04)

## Opción 7: preparación sin instalar
Importar paquete verificado, perfil B e instalador original. El informe compara productos y versiones registradas; conserva evidencias de servicios, SQL, red, discos, IIS, certificados y sistema operativo. No confirma edición/build/parches ni equivalencia exacta. No copia valores dependientes del host automáticamente. Revisar origen de instalador, firma, hash, requisitos y licencia. Los componentes exclusivos de B se preservan hasta revisar el histórico.

## Opción 8: ensayo SQL en laboratorio
Usar un tercer Windows Server dedicado y aislado, no A ni B, con SQL local independiente, TLS confiable, sysadmin, sin bases de usuario y sin servicios XProtect. Confirmar aislamiento manual: el programa no certifica la segmentación de red. Precrear carpeta protegida con acceso para SQL y operador y capacidad suficiente. Obtener SHA-256 de manifest.json desde origen por canal confiable. Copiar el paquete completo; no editarlo. Ejecutar opción 8, confirmar LABORATORIO. Se verifica encabezado e identidad, FILELISTONLY, espacio, VERIFYONLY con MOVE, restauración con nombres aleatorios DMS_LAB y archivos nuevos, RESTRICTED_USER y DBCC CHECKDB. No se usa REPLACE. Solo tipos D/L presentes, sin FILESTREAM. Los resultados se guardan fuera del paquete. No se borra ninguna base automáticamente; limpiar el laboratorio por procedimiento aprobado antes de repetir. Un error deja artefactos y requiere revisión. No ejecutar sobre sistemas reales de clientes.

## Instalación del Management Server
Milestone distingue SQL remoto conservado de SQL local trasladado. Para este proyecto la opción conservadora es copiar la configuración a SQL de destino, instalar la misma versión/build y validar antes de actualizar. La secuencia exacta depende de versión y topología; usar procedimiento oficial de migración y restauración programada. El CNF manual no se debe asumir portable a otra instalación. Evitar aplicar CNF y SQL indiscriminadamente. El instalador personalizado permite elegir componentes y SQL. La instalación silenciosa usa argumentos documentados por cada instalador, aún sin validar. No lanzar instalador sin verificar impacto en B. Licencia, contraseña de configuración, cuentas, certificados y cambio de identidad de red son controles manuales. No iniciar dos servidores de gestión independientes en producción.

## Referencias
- [Milestone Moving the management server](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/moving-the-management-server)
- [Milestone Custom installation](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/install-some-system-components--custom-option-)
- [Milestone Silent installation](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r1/en/installing-silently-through-a-command-line-shell)
- [Microsoft restore to new location](https://learn.microsoft.com/en-us/sql/relational-databases/backup-restore/restore-a-database-to-a-new-location-sql-server)
- [Microsoft RESTORE](https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-transact-sql)

La verificación SQL no demuestra que XProtect pueda iniciar ni que se conservaron grabaciones. Instalación real, restauración de configuración, corte y registro de grabadores siguen bloqueados hasta pruebas.
