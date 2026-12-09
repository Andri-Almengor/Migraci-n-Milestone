# Integración y certificación — fase 09A

## Expediente correlacionado (opción 12)
En un host autorizado, seleccionar paquete de origen, SHA-256 del manifiesto recibido por canal independiente, perfil B, instaladores y modalidad. Opcionalmente proporcionar lab-restore-report.json. Se vuelve a verificar el paquete y se contrastan los nombres de todas las bases, resultados CHECKDB y hash del manifiesto con el ensayo. Se generan migration-plan.json, destination-preparation.json e integration-dossier.json en una sola carpeta. Usar el plan resultante para crear el flujo persistente (opción 9). No se ejecutan operaciones automáticamente ni se eliminan bloqueos. Un informe con estructura correcta no acredita por sí solo autenticidad, aislamiento ni restauración real.

## Descubrimiento del instalador (opción 13)
En un tercer host de laboratorio aislado, sin servicios XProtect, con copia protegida de un EXE oficial y SHA-256 confirmado por canal confiable, indicar nombres reales A/B y carpeta local protegida. Confirmar DESCUBRIR. Se comprueba firma Authenticode, editor y hash, y se solicita exclusivamente --generateargsfile al EXE. No se utiliza --quiet ni se proporciona licencia. El propio binario se ejecuta: aislamiento y confianza del instalador son prerrequisitos del operador. Un archivo Arguments.xml con raíz esperada y salida 0 solo acredita descubrimiento preliminar. No se guardan valores XML en el reporte; proteger el XML y revisar manualmente los campos. Si falta resultado, revisar el intent antes de repetir. No utilizar en A/B.

## Secuencia oficial de migración
El traslado del Management Server se basa en respaldo programado y restauración SQL según topología; si cambia nombre/IP, Milestone exige reconfigurar y volver a registrar grabadores según su procedimiento. No aplicar CNF y SQL como dos restauraciones consecutivas. La licencia y la contraseña de configuración se introducen manualmente. Validar edición, build, requisitos, configuración, servicios y grabadores antes de autorizar un instalador para producción.

Fuentes:
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/moving-the-management-server
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/restore-system-configuration-from-a-scheduled-backup
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r1/en/installing-silently-through-a-command-line-shell
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/install-a-recording-server-silently

Pendiente 09B: comprobar los instaladores reales, automatizar configuraciones específicas revisadas, instalación/restauración aislada y pruebas funcionales de XProtect; después integrar ejecución y recuperación efectiva. No se ha certificado ninguna migración de producción.
