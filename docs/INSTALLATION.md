# Instalación de ensayo (fase 09B)

## Alcance
Solo instalación nueva en máquina virtual de laboratorio desechable, distinta de A y B, sin productos ni servicios XProtect, con snapshot previo y aislamiento real de las redes, SQL y cámaras de producción. No se admite actualización ni restauración productiva. El operador debe comprobar edición/build, requisitos y documentación de ese binario, y disponer de una licencia de ensayo autorizada. No usar licencia de cliente para activar un laboratorio sin autorización. Los controles locales no demuestran aislamiento físico o de red.

## Preparación
1. Ejecutar opción 13 en el laboratorio con instalador oficial y SHA-256 confiable. Conservar Arguments.xml original.
2. Crear una copia en una carpeta local con ACL restrictivas. Revisar todos los parámetros con documentación del instalador: selección de componentes, cuentas, SQL, rutas, hostname, red y certificado. Introducir exclusivamente valores del laboratorio. No copiar directamente credenciales ni endpoints del origen. La aplicación no deduce la selección de componentes desde el registro.
3. Opción 14 compara ambos XML y muestra solamente claves cambiadas. Solo admite el esquema KeyValueParametersOfStringString con claves únicas y estructura idéntica; variantes desconocidas requieren adaptador. No agregar parámetros. Rechaza credenciales detectadas, incluidas claves de contraseña no vacías. Esto no garantiza detectar todos los secretos. No enviar XML al repositorio.
4. Revisar manualmente el XML completo y confirmar que ningún parámetro apunta a producción. Obtener hash SHA-256 del XML revisado. Tener licencia local y snapshot. No instalar componentes en A/B.

## Ensayo
Opción 15: indicar carpeta de descubrimiento, EXE, SHA-256 original, XML revisado y SHA-256, licencia, nombres A/B, rol esperado y carpeta local protegida. Escribir INSTALAR LABORATORIO. Se comprueban firma, fabricante, hashes, estructura y host limpio. Ejecuta únicamente el comando oficial de instalación nueva con --quiet, --arguments y --license. No se solicitan contraseñas; la licencia no se copia a reportes. El instalador puede crear servicios, bases, archivos y reiniciar Windows. Las ACL, snapshot, aislamiento, licenciamiento, dependencias y configuración correcta requieren comprobación independiente. No se prueba el comando en un instalador real desde CI.

Se registra intención antes de ejecutar y se consume el expediente de descubrimiento para impedir reutilización automática. Resultado 0 no acredita instalación funcional; 3010/1641 se tratan de forma conservadora como posible reinicio pendiente, otros códigos como revisión requerida. Los códigos exactos deben contrastarse con el fabricante. Si no hay resultado tras reinicio, usar opción 16 para observar roles, productos y servicios. Validar versión/build y servicios en las herramientas oficiales, SQL y conexión de clientes. No repetir sin reconciliar; volver al snapshot limpio si procede, y obtener un descubrimiento nuevo. No automatizar rollback.

## Fuentes
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/es/installing-silently-through-a-command-line-shell
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/es/install-xprotect-vms-silently-using-a-dedicated-service-account
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/install-a-recording-server-silently

Los argumentos de instalación nueva no se usan para cambiar configuración durante una actualización. El modo documentado con cuenta dedicada puede exigir contraseña en texto plano en ENCRYPTEDPASSWORD; deliberadamente no se admite en este prototipo. El laboratorio no equivale a certificación para 2024 R2 ni ninguna otra compilación. Falta automatización de correspondencia de parámetros por versión y ensayos reales.
