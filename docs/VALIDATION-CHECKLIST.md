# Checklist de validación — versión preliminar 0.9.0

**No es una versión apta para producción.** Realizar las pruebas únicamente en máquinas de laboratorio desechables, con autorización, licencias de ensayo y datos ficticios o copias aprobadas. No conectar cámaras o grabadores de producción. La herramienta no reemplaza los procedimientos oficiales de la edición/build de Milestone.

## Registro de ensayo
- Fecha / responsable / ticket:
- Commit y SHA-256 de la distribución:
- Edición, release y build exacto origen y objetivo:
- Windows, SQL y .NET:
- Nombres de A, B y laboratorio:
- Identificador del snapshot y carpeta de evidencias:
- Resultado por prueba: aprobado / fallo / no ejecutado. Adjuntar evidencia, no secretos.

## 1. Distribución y entorno
- [ ] Verificar origen de ZIP/EXE y SHA-256 por canal confiable. La versión preliminar no está firmada.
- [ ] Instalar la herramienta en VM limpia con Windows Server Desktop Experience, PowerShell 5.1 x64 y permisos autorizados.
- [ ] Abrir accesos directos, comprobar navegación, formularios, textos, cierre y mensajes de error.
- [ ] Confirmar que instalación/desinstalación no modifica Milestone, SQL, servicios ni datos del workspace.
- [ ] Seleccionar carpeta local fuera de Program Files, con ACL restrictivas y espacio suficiente.
- [ ] Confirmar aislamiento de red, snapshot, licencias de ensayo y control de acceso a copias.
- [ ] Verificar certificados TLS confiables para SQL y API; nunca desactivar la validación.

## 2. Inventario, plan y respaldo
- [ ] Generar inventarios A/B, comprobar roles, servicios y versión contra las herramientas oficiales.
- [ ] Comparar API avanzada con Management Client: recuentos, GUID, dispositivos deshabilitados y almacenamiento.
- [ ] Confirmar SQL exacto, todas las bases necesarias, permisos y espacio; no asumir nombres salvo alcance del adaptador.
- [ ] Obtener CNF manual y respaldo SQL COPY_ONLY con checksums.
- [ ] Verificar paquete, hash de manifiesto recibido por canal independiente y rechazo de archivo alterado.
- [ ] Restaurar copia en tercer SQL vacío y comprobar CHECKDB y cobertura de bases.

## 3. Ensayo de migración misma versión (opción 22)
- [ ] Crear coordinador con paquete e instalador original verificados.
- [ ] Ejecutar preparación y revisar expediente.
- [ ] Obtener Arguments.xml del instalador original; revisar parámetros, componentes, SQL, cuentas y endpoints de laboratorio.
- [ ] Proporcionar licencia autorizada; comprobar instalación real, servicios, versión exacta y configuración de SQL.
- [ ] Detener servicios de laboratorio, verificar backup preventivo, restaurar Surveillance y comprobar CHECKDB.
- [ ] Recuperar contraseña de configuración mediante herramienta oficial y reactivar servicios manualmente.
- [ ] Obtener inventario posterior y comparar sitio, grabadores, hardware y cámaras por GUID.
- [ ] Verificar usuarios, permisos, reglas, alarmas, eventos, certificados, plugins y clientes.
- [ ] Probar video en vivo y reproducción con dispositivos de laboratorio.

## 4. Interrupciones y recuperación
- [ ] Salir antes y después de cada revisión; reabrir y confirmar persistencia.
- [ ] En VM desechable, ensayar interrupción controlada de un paso; verificar estado recovery-required sin reintento.
- [ ] Probar rechazo de evidencia modificada y segunda instancia del mismo flujo.
- [ ] Revisar estado de procesos/SQL, registrar reconciliación, abandonar y recuperar snapshot manualmente.
- [ ] Probar restauración desde copia previa siguiendo procedimiento oficial y documentar tiempo de recuperación.

## 5. Actualización y grabadores (bloqueados para producción)
- [ ] Confirmar cada salto por edición, versión/build y fuente oficial; catálogo actual sin aristas.
- [ ] Ensayar actualización sobre copia, con respaldo y validación funcional antes/después de cada salto.
- [ ] Comprobar nueva identidad de grabador, certificados, Device Packs, almacenamiento y registro.
- [ ] Mover hardware de laboratorio mediante Move Hardware por lote piloto.
- [ ] Comparar GUID y reproducción previa/posterior; comprobar Evidence Lock y demás dispositivos.
- [ ] Documentar estrategia de histórico; no retirar grabador fuente sin prueba independiente.

## 6. Puerta de producción
No marcar como listo por CI verde ni por completar el coordinador. Requiere pruebas reales firmadas por responsable técnico, procedimientos soportados por fabricante, adaptadores de corte A/B y rollback verificados, cobertura de histórico, ruta de upgrade confirmada, ventana de mantenimiento aprobada y autorización del cliente. La aplicación de esta versión no habilita esos cambios.

## 7. Ensayo específico 2024 R2
- [ ] Preparar VM A/B/LAB desechables, aisladas de producción, licencias autorizadas y snapshots. Registrar edición/build exacto XProtect, SQL/Windows, .NET y certificados; consultar documentación de esa release.
- [ ] Crear datos ficticios con dos grabadores y cámaras activadas/desactivadas y grabación habilitada/deshabilitada; capturar GUID, estados y reproducción inicial.
- [ ] Ejecutar inventario, CNF, paquete desde GUI en host SQL, verificar SHA-256 y restauración SQL de ensayo en instancia independiente limpia.
- [ ] Crear ensayo LAB, generar/revisar XML, instalar versión exacta, confirmar SQL real de Management Server. Detener servicios manualmente; generar preflight. Documentar vinculación, snapshot y autorización en archivo separado, revisar hashes.
- [ ] Ensayar rechazo de preflight modificado o instancia incorrecta; no borrar diarios ni reintentar si queda intento. Restaurar exclusivamente LAB, verificar checkpoint, CHECKDB y recuperación de snapshot. Documentar tiempos.
- [ ] Recuperar configuración mediante herramientas oficiales; reiniciar servicios de LAB. Comparar topología, usuarios y reglas; probar vídeo/reproducción de laboratorio. Estado desconocido no equivale a coincidencia.
- [ ] Registrar aprobado/fallo/no ejecutado con evidencias sin secretos. Si faltan VM, instalador o licencia, la etapa permanece pendiente.

## 8. Registro funcional 0.9.6 (fase 10D)
Requiere completar y revisar las cinco etapas del coordinador real de laboratorio, con inventario de origen no vacío y estados conocidos. Desde la carpeta instalada o portable ejecute en PowerShell autorizado:

```powershell
.\Start-LabValidation.ps1 -Mode Export -LabFolder 'D:\Lab\coordinador' -OutputRoot 'D:\Lab\evidencias'
```

La carpeta de salida debe existir y estar protegida. Copie functional-checklist.json a results.json; escriba el nombre del responsable en operator. No cambie identificadores, instrucciones, hashes de contexto ni banderas de aprobación. Cada resultado comienza not-tested. Tras comprobar realmente cada instrucción en el entorno aislado, escriba passed o failed y el nombre simple de un archivo de evidencia local (evidenceFile) con SHA-256 (evidenceSha256). Use Get-FileHash -LiteralPath para calcularlo. Puede usar capturas, texto, informes o vídeo autorizado sin secretos. No confunda los datos de CI con evidencia real. Mantenga pendiente lo no comprobado; no conecte producción para completar un check. Para evaluar:

```powershell
.\Start-LabValidation.ps1 -Mode Assess -LabFolder 'D:\Lab\coordinador' -OutputRoot 'D:\Lab\evidencias' -ResultsFile 'D:\Lab\results.json' -EvidenceFolder 'D:\Lab\capturas'
```

El informe indica pendientes/fallos/comprobaciones reportadas por operador. Revalida el diario, el paquete y los GUID, compara todos los checks y sus hashes de evidencia. No comprueba contenido de capturas, autenticidad, ni vídeo real automáticamente. El check lab-history se limita a grabaciones de ensayo; nunca certifica histórico productivo o retiro de B. Incluso todos los checks aprobados mantienen producción, actualización y retiro bloqueados. No es obligatorio marcar todos como aprobados para guardar un informe. La interfaz gráfica de registro queda pendiente; este kit independiente evita modificar el diario durante la revisión.

## 9. Auditoría integral 11A (0.9.16)
Usar solo evidencias del mismo sitio y laboratorio, tras completar el coordinador de gestión, el expediente funcional, el traslado y revisión histórica. Ejecutar `Start-IntegrationReview.ps1 -LabFolder ... -FunctionalResults ... -FunctionalEvidenceFolder ... -JournalFolder ... -PlanHash ... -CurrentProfile ... -HistoryResults ... -HistoryEvidenceFolder ... -OutputRoot ...` con carpetas locales protegidas. Correlaciona la base original revisada con baseline del traslado; exige que el nuevo grabador sea la única identidad adicional y que no cambien hardware, cámaras ni estados. Si los lotes o identidad no coinciden, no reevalúa histórico. Conserva informe y resultados funcionales y referencia al informe histórico. No sustituye ensayo real ni firma técnica. Una revisión incompleta o error de validación exige detenerse; nunca repetir acciones externas automáticamente. El expediente no comprueba autenticidad, ni equivale a snapshot atómico de ambos diarios. Mantener copias independientes y evidencias originales. Antes de producción son imprescindibles pruebas reales de instalación/restauración, corte A/B, rollback, compatibilidad por build, POST oficial y reproducción/retención. No retirar B.

## 11B — panel central
- [ ] Verificar navegación, selección local e invalidación de resultados al cambiar campos.
- [ ] Consultar diarios vacíos, válidos e inválidos; distinguir consulta de auditoría.
- [ ] Ejecutar auditoría con expedientes completos del mismo laboratorio y con discrepancias; revisar informe, hash y bloqueos.

## 11C — integración sintética automatizada
CI ejecuta `tests/Test-IntegratedEvidence.ps1` en Windows PowerShell 5.1. Usa archivos ficticios no ejecutables, cadenas de diario simuladas y validadores reales de lectura. Cubre expediente completo, worker gráfico, interrupción, discrepancias de sitio/topología y alteraciones de hashes. La distribución exige aprobar este job. Consulte artifact integration-test-diagnostics. Los datos no son evidencia de cliente; no usar para certificar producción. Los pasos reales de SQL, instalación, corte A/B, SDK/REST y reproducción requieren laboratorio independiente.

## 11D.1 — piloto API experimental
- [ ] Verificar contrato exacto de versión/edición/build, Gateway local TLS, snapshot y aislamiento físico de laboratorio. No usar producción.
- [ ] Completar coordinador, referencia previa y primer lote abierto; verificar 8 comprobaciones y hash de preflight.
- [ ] Ensayar rechazo de hash/host/topología incorrectos sin POST. En laboratorio real autorizado, ejecutar una única solicitud y observar tarea persistida. No repetir ante pérdida de respuesta; conciliar externamente.
- [ ] Confirmar reproducción, Evidence Locks, almacenamiento y retención antes de Record. Nunca retirar origen. Sin certificación real por CI.

## 11E.1 — expediente de aceptación (0.9.25)
Solo laboratorio desechable. Preparar A y B aislados y VM de recuperación, instalar versión exacta y crear grabaciones de prueba con cámaras habilitadas y deshabilitadas. Conservar distribución y hash por canal independiente. Antes de operar acordar RTO (tiempo máximo de recuperación) y RPO (pérdida de datos máxima tolerada), medir intervalos UTC, tiempo de recuperación y huecos reales por cámara. No se fijan umbrales universales. Ejemplo de planificación (sustituir todos los valores por los reales del laboratorio, no producción):

```powershell
.\Start-LabAcceptance.ps1 -Mode Plan -OutputRoot 'D:\Lab\evidencias' -Scenario SameVersion -HostA 'LAB-A' -HostB 'LAB-B' -SiteId '<GUID>' -Edition 'Professional+' -SourceRelease '2024 R2' -TargetRelease '2024 R2' -SourceBuild '<build>' -TargetBuild '<build>' -DistributionHash '<SHA256>' -Confirmation 'PLANIFICAR ENSAYO AISLADO'
```

Conservar hash del plan. Completar copia de plantilla (operator, result, evidenceFile, evidenceSha256), sin cambiar instrucciones ni banderas. 17 pruebas en SameVersion; WithUpgrade añade tres y exige releases distintos, sin autorizar una ruta. Ensayos manual y API en escenarios separados; no mover el mismo hardware dos veces por el mismo intento. Registrar resultados con `Start-LabAcceptance.ps1 -Mode Assess -OutputRoot ... -PlanFile ... -PlanHash ... -ResultsFile ... -EvidenceFolder ... -Confirmation 'REGISTRAR ENSAYO AISLADO'`. `Template` permite recuperar plantilla original sin resultados. Mantener pendientes si faltan pruebas; los fallos exigen revisión antes de continuar. El expediente valida integridad de archivos, no ejecuta ni revalida automáticamente los diarios enlazados, contenido, RTO/RPO o aislamiento. Ejecutar auditorías individuales y conservar sus expedientes originales; la revisión independiente debe comprobarlos. No autoriza producción, actualización, recuperación o retiro de B. CI sintético no es ensayo real. 
