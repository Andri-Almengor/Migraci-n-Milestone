# Restauración de configuración de gestión — fase 09C

## Alcance
Ensayo en VM desechable, aislada de producción y distinta de A/B. No se permite usar el adaptador en servidores de clientes. El procedimiento oficial de traslado para SQL local consiste en respaldar, instalar gestión en destino y restaurar SQL. El CNF manual no se utiliza como una segunda restauración ni se presume portable. Para SQL remoto conservado, seguir otro procedimiento oficial; este adaptador no lo implementa.

El adaptador inicial solo admite la base original Surveillance, SQL local independiente de la misma versión mayor, sin TDE/HA, un MDF y un LDF, gestión recién instalada mediante fase 09B con código 0 y versión registrada idéntica a origen. Edición/build/parches exactos, licencia, ACL, espacio, snapshot previo, vinculación SQL, ausencia de conexiones a producción e identidad de laboratorio deben confirmarse manualmente. No se automatizan contraseñas ni modificaciones de identidad de red. No se admiten casos de reinicio sin resultado ni otras bases (logs, plugins, etc.).

## Procedimiento
1. En VM separada, instalar versión original con la fase 09B. Conservar carpeta de intento, resultado y snapshot. Revisar en Management Client la base y la instancia reales de la nueva instalación. Confirmar que es una instalación exclusiva de gestión, con la base Surveillance desechable. No incluir cámaras ni grabadores reales.
2. Copiar paquete del origen por canal protegido, verificar hash del manifiesto por canal independiente. Indicar perfil B original (no el del laboratorio). En Windows detener manualmente Management Server, Event Server, IIS y todos los servicios Milestone del laboratorio. Evitar conexiones SQL a Surveillance.
3. Opción 17: indicar paquete, hash confiable, perfil B, carpeta instalación de ensayo, endpoint SQL local, nombre SQL exacto observado en SSMS y carpeta protegida. Confirmar RESTAURAR LABORATORIO. Se verifica identidad, versión registrada, encabezado, hash, versión mayor SQL, rutas y sesiones; crea respaldo COPY_ONLY de la base de laboratorio antes de ejecutar RESTORE WITH REPLACE exclusivamente sobre Surveillance del laboratorio. No fuerza desconexiones. Comprueba DBCC CHECKDB y estado de base. SQL puede consumir espacio y tiempo; verificar capacidad total incluida la copia previa. Si falla, no iniciar servicios ni reintentar a ciegas; conservar intent y checkpoint, revisar SQL y recuperar snapshot por procedimiento aprobado.
4. Con aislamiento confirmado, completar recuperación de contraseña de configuración y registro de servicios mediante herramientas oficiales de la versión. Reiniciar servicios manualmente según procedimiento. No conectar grabadores de producción al laboratorio. Obtener perfil avanzado del laboratorio con rol Destination mediante opción 4.
5. Opción 18 compara GUID de sitio, grabadores, hardware y cámaras de origen/observado. Requiere resultado SQL del laboratorio y hash de manifiesto. Revisar diferencias, cuentas, reglas, roles, permisos, alarmas, eventos, certificados y pruebas funcionales. La observación no comprueba conectividad, video ni histórico; no aprueba upgrade. Crear un punto de recuperación nuevo tras validar antes de cualquier actualización.

El respaldo de la instalación desechable no es rollback automático. La operación productiva A/B, cambio de URL y registro de grabadores siguen pendientes de validación. Si cambia hostname/IP de gestión, el procedimiento oficial exige reconfigurar cada Recording Server y volver a registrarlo; no manipular IDs ni tablas internas.

## Referencias
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/moving-the-management-server
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2025r3/en/restore-system-configuration-from-a-scheduled-backup
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/restore-system-configuration-from-a-manual-backup
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/system-configuration-password

Referencias de diseño, no certificación de 2024 R2. Validar procedimientos en la edición/build reales antes de ejecutar.

## Revisión previa obligatoria (10C.6)
La consola genera informe SQL previo sin modificación; exige archivo separado de atestación con SHA-256. La atestación debe registrar responsable, VM/snapshot, identidad SQL y evidencia de que Management Server utiliza la instancia desechable; no incluir contraseñas. El motor vuelve a comprobar identidad de base, fecha de creación, mapeo, versión y hashes de respaldo, perfil B e intención de instalación. No verifica automáticamente que la aplicación use la instancia: es revisión manual. Los informes anteriores sin los nuevos campos requieren preflight nuevo. No se automatiza el rollback. CI sintético no demuestra restauración SQL real.
