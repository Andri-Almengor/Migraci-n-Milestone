# Diagnóstico avanzado (fase 02)

## SQL Server
El operador verifica en las herramientas de configuración de XProtect el endpoint SQL real y lo introduce. SQL puede estar en A, B o un tercero. Se conecta con la identidad Windows actual, cifrado y certificado confiable, sin pedir contraseñas ni cambiar permisos. No se ejecutan BACKUP, RESTORE ni DDL. Las vistas de catálogo revelan versión, edición, collation, modo de autenticación, estados de bases, recuperación, compatibilidad, cifrado, tamaños asignados y rutas. Nombres Surveillance son candidatos, no identificaciones confirmadas. La visibilidad depende de permisos.

## XProtect
Introducir URL HTTPS del API Gateway y un token vigente obtenido mediante el mecanismo oficial de autenticación; el token se pide oculto y no se guarda. No se instala ningún SDK ni se cambia la configuración del Gateway. No se aceptan HTTP, redirecciones ni desactivación de validación TLS. La consulta de sitios, grabadores y colecciones de hardware, cámaras y almacenamiento debe probarse en la versión objetivo. La visibilidad depende de permisos y versión; rutas no admitidas se registran como error, no como inventario vacío. No se descargan grabaciones. Solo se proyectan campos explícitos; revisar perfiles antes de compartirlos.

## Validación de laboratorio
Comparar recuentos (incluidos deshabilitados), IDs, almacenamiento y rutas contra Management Client; contrastar bases y archivos con SSMS. Verificar autenticación y certificados sin bypass. No utilizar un resultado observado como prueba de cobertura total. Pendientes: identificación automática de SQL vinculado, autenticación integrada MIP, edición/build/parches confirmados, paginación por versión, archivos de configuración seguros y matriz de actualización.

## Referencias
- [Milestone Configuration API](https://doc.developer.milestonesys.com/mipvmsapi/api/config-rest/v1/)
- [Milestone REST sample](https://doc.developer.milestonesys.com/mipsdk/samples/ComponentSamples/RestfulCommunication/README.html)
- [Microsoft sys.databases](https://learn.microsoft.com/en-us/sql/relational-databases/system-catalog-views/sys-databases-transact-sql)
- [Microsoft sys.master_files](https://learn.microsoft.com/en-us/sql/relational-databases/system-catalog-views/sys-master-files-transact-sql)
