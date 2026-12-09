# Intercambio A/B y protección del histórico (fase 07)

## Secuencia de referencia
A es originalmente Management Server; B es Recording Server. Primero migrar y validar gestión en B con la versión original y con un plan de corte aprobado. Si se actualiza, comprobar compatibilidad de todos los componentes antes del traslado de hardware. No detener el grabador B ni cambiar su identidad por el simple hecho de instalar gestión. Si se necesita cambiar nombre/IP de A o B, revisar registro de grabadores, certificados, DNS y dependencia del acceso histórico antes de actuar. Mantener un único Management Server activo para la configuración de producción.

Registrar A como grabador con identidad nueva y única; validar conectividad, Device Packs (mismas versiones que origen del hardware), licencias, rutas, retención y capacidad. Confirmar soporte por edición y versión. En Management Client, utilizar Move Hardware, seleccionar hardware de B, A y almacenamiento para futuras grabaciones. Solo mover entre grabadores del mismo sitio. No usar la opción de servidor desconectado si volverá a estar disponible. No volver a agregar cámaras como hardware nuevo si se requiere conservar identidades.

## Histórico
Move Hardware cambia dónde se graba el video nuevo, no copia automáticamente el histórico. Los medios anteriores permanecen en B hasta vencimiento de retención o eliminación; Evidence Lock puede mantenerlos indefinidamente. Mantener servicio y almacenamiento B accesibles durante la transición. Si B debe dejar totalmente de ser Recording Server antes de vencer la retención, obtener procedimiento de conservación/traslado de medios confirmado por Milestone para el caso concreto o exportar el material requerido, con aceptación expresa de las diferencias de acceso. Un export no equivale a mantener el histórico integrado en la línea de tiempo. No copiar archivos de medios activos indiscriminadamente ni borrar registros, rutas o evidencia. El procedimiento Replace a recording server reutiliza identidad para sustitución, no es equivalente a mover hardware; nunca iniciar dos grabadores con el mismo ID.

## Opción 11
Capturar inventario avanzado de A antes del cambio, perfil local de B y, si existe, perfil avanzado de B después del traslado, con credenciales autorizadas y misma cobertura. Seleccionar GUID de grabador B y GUID nuevo de A, confirmados contra Management Client. La herramienta verifica estructura, IDs únicos y recuentos internos, limita el análisis a un sitio observado, propone hardware y compara asignaciones antes/después de todas las cámaras y hardware observados. También alerta sobre cambios de estado y otros grabadores desaparecidos. No valida permisos, cobertura real, identidad física ni reproducción. El JSON y CSV se guardan en una carpeta protegida. El CSV de cámaras es una hoja de trabajo; no se importa como autorización. No contiene nombres para evitar interpretar datos libres como fórmulas.

Para cada cámara aplicable comprobar Smart Client: video en vivo, reproducción posterior, reproducción anterior al corte en más de un punto, hora UTC y evidencias. Si estaba deshabilitada o no grababa, documentar la excepción con evidencia. Revisar audio, entradas/salidas, metadatos, reglas y Evidence Lock por separado. Registrar exportaciones verificadas o retención vencida cuando corresponda. No aprobar retiro de B hasta demostrar conservación conforme a requisitos del cliente. Toda evaluación queda bloqueada, incluso cuando las asignaciones coinciden. No se han probado las APIs contra el sistema real.

## Fuentes oficiales
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/moving-hardware
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/move-hardware
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/evidence-locks
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r1/en/replace-a-recording-server
- https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/moving-the-management-server

Validar estos procedimientos en la edición y compilación originales y objetivo. No se incluye automatización de producción, traslado físico de medios ni recuperación automática.
