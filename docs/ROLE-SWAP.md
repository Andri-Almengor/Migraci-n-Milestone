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


## 10E.1 — Diario de lotes (preview 0.9.8)
Solo observación de ensayo aislado y autorizado. Primero completar el traslado de gestión en B mediante procedimiento oficial, confirmar que A ya no ejecuta gestión, registrar A como grabador distinto y mantener el grabador B operativo. El software no instala roles ni mueve hardware con este diario. Capturar perfil avanzado Destination en el nuevo Management B antes de mover nada; verificar GUID físicos, cobertura, almacenamiento, Device Packs, conectividad y retención manualmente. Un hardware puede incluir varias cámaras y dispositivos asociados.

En PowerShell autorizado desde la carpeta instalada, con una carpeta de trabajo existente:

```powershell
$plan = .\Start-RecorderTransition.ps1 -Mode Plan -Profile 'D:\Lab\baseline-B.json' -OutputRoot 'D:\Lab\expedientes' -SourceRecorder 'GUID-B' -TargetRecorder 'GUID-A' -BatchSize 5 -Confirmation 'ENSAYO AISLADO'
$plan

```
Sustituir GUID-B y GUID-A por los GUID reales observados. Guardar carpeta y planHash por canal independiente. El primer lote contiene un único hardware; siguientes lotes tienen hasta BatchSize (1–50). Orden determinista por GUID. No equivale a priorización por criticidad; revisar el piloto antes de ejecutar cualquier acción.


```powershell
$ctx = @{JournalFolder=$plan.folder; PlanHash=$plan.planHash}
.\Start-RecorderTransition.ps1 -Mode Status @ctx
$open = .\Start-RecorderTransition.ps1 -Mode Begin @ctx -Profile 'D:\Lab\before-pilot.json' -Confirmation 'REGISTRAR LOTE DE ENSAYO'
$open

```
Begin registra intención y comprueba topología esperada antes del lote; NO mueve hardware ni autoriza producción. Usar solo el asistente oficial Move Hardware en laboratorio y exclusivamente los hardwareIds indicados. Si hay una interrupción, consultar Status y reconciliar antes de actuar: no volver a Begin ni repetir la acción a ciegas. Template permite volver a exportar la plantilla del lote abierto. Copiar la plantilla a review.json y completar operator y las comprobaciones passed/failed/not-tested; adjuntar nombre simple y SHA-256 de cada evidencia comprobada dentro de carpeta local protegida. Verificar vídeo nuevo y anterior, Evidence Lock, retención, estados y dispositivos no cámara, documentando ausencia comprobada cuando corresponda. No incluir secretos.


```powershell
.\Start-RecorderTransition.ps1 -Mode Record @ctx -Profile 'D:\Lab\after-pilot.json' -ResultsFile 'D:\Lab\review.json' -EvidenceFolder 'D:\Lab\capturas' -Confirmation 'REGISTRAR RESULTADO DE ENSAYO'
.\Start-RecorderTransition.ps1 -Mode Status @ctx

```
Record contrasta el inventario con el baseline original y todos los lotes acumulados; verifica también dispositivos que no debían cambiar. Si hay diferencias, bloquea el diario; si la topología coincide pero hay resultados fallidos o pendientes, también bloquea. No se permite saltar o repetir lotes. Cada consulta vuelve a comprobar hashes del plan, snapshots, cadena de resultados y archivos de evidencia. Mantenerlos bajo ACL restrictivas y conservar copias externas; los hashes no autentican contenido ni detectan todos los posibles truncamientos o manipulación local deliberada. El diario no comprueba que la operación externa ocurrió ni certifica acceso al vídeo: depende de observación y revisión humana. Tras completar todos los lotes, el retiro de B sigue bloqueado. En caso de fallo, detener, conservar diarios, reconciliar manualmente y preparar un nuevo plan solo después de revisión autorizada; no borrar registros.

Referencia SDK: https://doc.developer.milestonesys.com/mipsdk/gettingstarted/intro_movehardware.html — explica que los GUID se conservan mientras el histórico permanece en el servidor original. La API del SDK no se integra todavía: requiere validar compatibilidad de edición/build, autenticación y tareas del servidor en laboratorio real.

## 10E.2 — interfaz 0.9.9
En Traslado por lotes, seleccione perfil avanzado Destination, GUID B y A, tamaño y confirmación ENSAYO AISLADO para crear el diario. Guarde el hash original fuera del diario. Consulte/reabra con carpeta y hash; solo se habilitan acciones según el estado validado. Con perfil previo nuevo y REGISTRAR LOTE DE ENSAYO registre intención. Use la plantilla exportada (puede regenerarla mientras el lote está abierto), complete una copia JSON, seleccione evidencia y perfil posterior nuevo, y escriba REGISTRAR RESULTADO DE ENSAYO. Tras errores consulte de nuevo; no repita el traslado. El motor original vuelve a verificar la cadena y las evidencias. La interfaz no ejecuta Move Hardware ni autoriza retiro.

## 10E.3 — editor gráfico 0.9.10
Con lote abierto, seleccione carpeta de evidencias y pulse Cargar comprobaciones (deje el JSON vacío para empezar, o seleccione un borrador guardado para reabrir). Indique responsable, seleccione cada fila, lea su instrucción, elija resultado y adjunte archivo local para aprobadas/fallidas; registre la fila. Guarde con GUARDAR REVISION DE LOTE; se genera un JSON nuevo, no se sobrescribe ni se cierra el lote. El campo de revisión queda asociado al archivo guardado. Para editar otra vez, reabra el borrador. Para cerrar, revise perfil posterior y registre resultado con la confirmación anterior. Un borrador con pendientes puede guardarse, pero registrarlo definitivamente bloquea el diario. Cambios de carpeta/hash/evidencias descartan la edición en memoria: guarde primero. No se aprueba producción ni retiro.

## 10E.4.1 — descubrimiento oficial REST (0.9.11)
En el nuevo Management B de laboratorio aislado, antes de Begin, capture baseline avanzado con Gateway HTTPS. Consulte el mismo diario y hash independiente. Desde PowerShell autorizado:

```powershell
.\Start-RecorderTransition.ps1 -Mode ProbeApi -JournalFolder 'D:\Lab\diario' -PlanHash 'SHA256_REAL' -Gateway 'https://lab-b.example.local' -Confirmation 'CONSULTAR API DE ENSAYO'
```
El token temporal se solicita de forma segura; no se guarda en informes. El comando compara topología viva con baseline y lotes revisados, verifica propietario y anuncio `MoveHardware` con GET /hardware/{id}?tasks. Genera evidencia JSON y SHA-256. La referencia oficial documenta `POST /hardware/{id}?task=MoveHardware` con `destinationRecordingServer` como referencia `recordingServers/<guid>`. Este comando no envía POST ni certifica esquema/edición/build, no mueve medios ni confirma vídeo. Si faltan tareas o cambia topología, no ejecutar movimiento; revisar permisos, formato y compatibilidad con 2024 R2. El flujo manual original permanece separado; ningún informe habilita ejecución. Fuentes: https://doc.developer.milestonesys.com/mipvmsapi/api/config-rest/v1/ y https://doc.developer.milestonesys.com/mipsdk/gettingstarted/intro_movehardware.html .

## 10E.4.2 — contrato de tarea y seguimiento (0.9.12)
El descriptor POST es candidato (referencia tipada al grabador; formato exacto pendiente de validar en 2024 R2). El transporte de envío solo es sintético: crea intención exclusiva antes de simular y conserva intención aun si la respuesta se pierde o es inválida. No repetir. No se distribuye un comando que envíe POST al VMS. Para observar una tarea real ya iniciada externamente, con lote abierto de un único hardware, conserve localmente la respuesta JSON original sin secretos y use `Start-RecorderTransition.ps1 -Mode InspectApiTask -JournalFolder ... -PlanHash ... -Gateway ... -TaskReceiptFile ... -Confirmation 'CONSULTAR TAREA DE ENSAYO'`. Consulta GET del ID numérico y verifica sitio; no verifica asociación entre tarea y hardware, no altera el diario de revisión ni sustituye perfil posterior, pruebas de vídeo o histórico. Si falta respuesta o estado es desconocido, reconciliar sin repetir. No ejecutar TaskCleanup ni Stop desde la herramienta. Referencia: https://doc.developer.milestonesys.com/mipvmsapi/api/config-rest/v1/ (Tasks).

## 10E.5 — reconciliación tras interrupción (0.9.13)
Reabra el mismo diario y hash independiente. Capture un perfil avanzado Destination nuevo en B con inventario completo; seleccione el archivo en Traslado por lotes y pulse Reconciliar tras interrupción, o use `Start-RecorderTransition.ps1 -Mode Reconcile -JournalFolder ... -PlanHash ... -Profile ...`. Se compara inventario contra los lotes revisados y el lote actual, sin permitir cambios futuros o inesperados. El informe y la copia del perfil se guardan en subcarpeta nueva con hashes de plan, baseline, intención (si existe), resultado anterior y perfil. Origen no demuestra que una tarea falló; destino no demuestra que vídeo/histórico funciona; parcial, movimiento sin intención o diferencias exigen detenerse. Consulte tareas oficiales y no reenvíe automáticamente. No modifica el diario ni autoriza retiro. El perfil es una observación aportada por el operador, no certifica frescura o autenticidad. El estado de botones de diagnóstico no reemplaza los controles del motor ni la revisión humana.

## 10F.1 — muestreo histórico final (0.9.14)
Según el Administrator manual de XProtect 2024 R2, pp. 81 y 334–336, grabaciones nuevas quedan en destino, antiguas permanecen en origen hasta expiración o eliminación y Evidence Lock mantiene su propia retención. Revisar recuperaciones remotas canceladas. Conservar B y medios; no modificar retención ni locks. Tras revisar todos los lotes, capture perfil Destination nuevo y ejecute `Start-RecorderTransition.ps1 -Mode HistoryTemplate -JournalFolder ... -PlanHash ... -Profile ...`. Complete copia con responsable, resultado y evidencia. Documente UTC/duración/identidad en evidencia; tres puntos históricos son muestreo, no cobertura continua. Documente ausencia verificable; fallos y huecos sin explicación no deben aprobarse. Cámara deshabilitada o sin grabación actual no implica ausencia de histórico. Ejecute `Start-RecorderTransition.ps1 -Mode HistoryAssess -JournalFolder ... -PlanHash ... -Profile ... -ResultsFile ... -EvidenceFolder ... -Confirmation 'REGISTRAR MUESTREO HISTORICO'`. Revalida cadena y topología, conserva perfil/resultados e informe con hashes. Operador verifica autenticidad y contenido; no comprueba automáticamente reproducción, frescura ni cobertura. Retiro bloqueado aun con todos los resultados aprobados. Registro previo al corte y editor gráfico pendientes. Fuente: https://doc.milestonesys.com/mc/pdf/2024r2/en-US/MilestoneXProtectVMSproducts_AdministratorManual_en-US.pdf .

## 10F.2 — referencia previa y comparación (0.9.15)
Antes de Begin del primer lote, seleccionar perfil Destination actual, carpeta de evidencias y diario; cargar revisión histórica previa con el JSON vacío (o un borrador previo válido). Registrar cada muestra con GUID, UTC y duración en su evidencia. Guardar borrador con GUARDAR REVISION DE LOTE y registrar con REGISTRAR HISTORICO PREVIO en confirmación superior. Solo una revisión sin fallos/pendientes crea referencia fija no sobrescribible; diagnósticos incompletos se conservan. Los comandos CLI equivalentes son HistoryPreTemplate y HistoryPreAssess. Después del último lote, cargar revisión posterior (limpiar campo JSON antes de nueva plantilla), guardar y evaluar con REGISTRAR MUESTREO HISTORICO. Repetir los intervalos exactos de la referencia previa; la tabla compara estados por identificador y hashes, no autentica contenido ni verifica igualdad de intervalos. Sin referencia previa se reporta ausencia; nunca se reconstruye como si fuera anterior. No se obliga a diarios antiguos a retroceder. No retirar B. Guarde evidencia protegida y copia independiente del índice y hashes; no se certifica tiempo de captura ni manipulación deliberada. 
