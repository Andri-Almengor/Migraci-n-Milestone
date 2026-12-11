# DMS XProtect Migration Manager

Herramienta interna de DMS para preparar migraciones y actualizaciones de Milestone XProtect en Windows Server.

**Estado: fase 09F — distribución preliminar 0.9.0 y validación técnica. Producción bloqueada; no certificada.**

## Interfaz gráfica (previsualización)

En Windows Server con Desktop Experience, ejecutar `Start-Desktop.cmd` o `powershell.exe -NoProfile -STA -File .\Start-Desktop.ps1`. Permite elegir carpeta de trabajo, generar inventarios y planes, verificar paquetes, preparar destino y consultar progreso persistente. Los módulos interactivos especializados se abren en consola. No es una herramienta certificada para producción.

Para crear el ZIP portable: `.\build\New-PortablePackage.ps1`. Para compilar el instalador EXE con Inno Setup 6: `.\build\New-InstallerPackage.ps1`. Ver [guía de escritorio y distribución](docs/DESKTOP.md).

## Distribución y pruebas

El pipeline Windows compila ZIP y EXE, verifica hashes y ejecuta pruebas de carga de WPF y CLI desde el paquete y la instalación, además de desinstalación. El artefacto se publica solo si todas las comprobaciones pasan. La disponibilidad del EXE depende del resultado de Actions; no se afirma que esté compilado hasta confirmarlo. Ver [distribución](docs/DISTRIBUTION.md) y [checklist de validación](docs/VALIDATION-CHECKLIST.md).

## Inicio rápido

Requisitos: Windows Server con Windows PowerShell 5.1 de 64 bits. Ejecutar desde una consola de administrador para obtener un inventario más completo. No se cambia la política de ejecución del equipo.

```powershell
powershell.exe -NoProfile -File .\Start-Migration.ps1
```

También se puede ejecutar sin menú:

```powershell
.\Start-Migration.ps1 -Mode Inventory -Role Origin -Workspace D:\DMS-Migrations
.\Start-Migration.ps1 -Mode Inventory -Role Destination -Workspace D:\DMS-Migrations
.\Start-Migration.ps1 -Mode Plan -OriginProfile D:\Transfer\origin.json -DestinationProfile D:\Transfer\destination.json -Operation SwapAndUpgrade -SourceInstaller D:\Installers\original.exe -TargetInstaller D:\Installers\nuevo.exe -Workspace D:\DMS-Migrations
```

Copiar los perfiles entre equipos por un canal autorizado. Cada ejecución crea una carpeta nueva con un JSON; los perfiles contienen información interna de infraestructura y deben mantenerse fuera del repositorio. El rol seleccionado es la intención del operador, no una afirmación de la función detectada.

## Diagnóstico avanzado

Usar opción 4 del menú o ejecutar:

```powershell
.\Start-Migration.ps1 -Mode Inventory -Role Origin -Advanced -SqlServer "SQLHOST\INSTANCE" -Gateway "https://management.example" -Workspace D:\DMS-Migrations
```

SQL usa la identidad Windows actual y un certificado confiable. El token XProtect debe obtenerse por el flujo oficial y se pide de forma oculta. No se desactiva TLS. El endpoint SQL lo confirma el operador; una instancia detectada no demuestra que sea la usada por XProtect. Consultar [diagnóstico avanzado](docs/ADVANCED-INVENTORY.md).

## Respaldos

Opción 5 crea respaldos SQL COPY_ONLY con checksum y empaqueta un .cnf manual y un perfil de origen. Opción 6 verifica integridad SHA-256 del paquete. Consultar [requisitos, pausas y límites](docs/BACKUP.md). No ejecutar en producción hasta validar con SQL y XProtect reales.

## Preparar destino y ensayo

Opción 7 genera comparación de configuración e instalador original. Opción 8 permite restaurar únicamente en un laboratorio SQL separado, vacío y autorizado. Consultar [preparación y ensayo](docs/DESTINATION.md). No habilita migración de producción.

## Coordinador persistente

Opción 9 crea o reabre un flujo de Preparación o Simulación a partir de un plan. Guarda revisiones y controla dependencias, revisión manual, interrupciones y recuperación. No despacha módulos automáticamente ni autoriza producción. Ver [coordinación y recuperación](docs/WORKFLOW.md).

```powershell
.\Start-Migration.ps1 -Mode Workflow -WorkflowFolder D:\DMS-Migrations\ruta-del-flujo
```

## Compatibilidad y actualización

Opción 10 solicita edición, versiones, instaladores y requisitos del entorno. Busca saltos explícitamente documentados en el catálogo y genera un informe bloqueado. No supone compatibilidad por antigüedad ni ejecuta instaladores. Ver [actualizaciones](docs/UPGRADE.md).

## Intercambio de roles

Opción 11 evalúa el traslado de hardware de B a A, compara IDs antes/después y genera una hoja de validación de cámaras e histórico. El retiro de B sigue bloqueado. Ver [intercambio de roles](docs/ROLE-SWAP.md).

## Integración y certificación

Opción 12 reúne el paquete validado, perfil B, instaladores y ensayo SQL en un expediente correlacionado. Opción 13 obtiene Arguments.xml del instalador oficial únicamente en un laboratorio separado. Ver [integración](docs/INTEGRATION.md). No ejecuta instalaciones ni actualizaciones de producción.

Opciones 14–16: comparación de XML, instalación nueva en VM de laboratorio desechable y observación posterior. Requieren instalador, licencia y argumentos autorizados; no usar en A/B. Ver [instalación de ensayo](docs/INSTALLATION.md).

Opciones 17–18: restauración de Surveillance exclusivamente en Management Server de laboratorio desechable y comparación de topología posterior. Incluye respaldo previo de la base de laboratorio. Ver [restauración de gestión](docs/MANAGEMENT-RESTORE.md). No utilizar en A/B.

Opciones 19–21: salto de actualización documentado en laboratorio, observación posterior y evaluación de lotes de hardware. El catálogo actual no contiene transiciones confirmadas; el lanzamiento queda bloqueado. Ver [actualización e intercambio](docs/UPGRADE-REHEARSAL.md).

Opción 22 (pestaña Laboratorio): coordina preparación, descubrimiento, instalación original, restauración y comparación de configuración en una VM desechable. Registra intención, resultados y revisiones; no reintenta operaciones interrumpidas. Ver [coordinador de ensayo](docs/LAB-COORDINATOR.md). No incluye actualización ni traslado efectivo de producción.

## Estructura

- `src/UpgradeRehearsal.psm1`: respaldo, puerta de compatibilidad y asistente de actualización.
- `src/RecorderTransition.psm1`: comparación de lotes de hardware por GUID.
- `src/ManagementRestoreLab.psm1`: restauración SQL restringida a laboratorio.
- `src/ManagementValidation.psm1`: comparación de configuración recuperada.
- `src/InstallerConfiguration.psm1`: comparación estructural de argumentos.
- `src/InstallerLab.psm1`: ejecución de ensayo y observación posterior.
- `src/Integration.psm1`: correlación de informes y manifiesto.
- `src/InstallerDiscovery.psm1`: descubrimiento controlado de argumentos oficiales.
- `src/ui/`: interfaz WPF y tareas en segundo plano.
- `Start-Desktop.cmd` y `Start-Desktop.ps1`: lanzamiento gráfico.
- `build/New-PortablePackage.ps1`: distribución portable con lista explícita de archivos.
- `src/RoleSwap.psm1`: topología y comparación por GUID, protección del histórico.
- `src/RoleSwapConsole.psm1`: selección de grabadores y reportes.
- `config/compatibility/catalog.json`: requisitos y transiciones documentadas por edición.
- `src/UpgradeCompatibility.psm1`: evaluación de entorno y resolución de rutas.
- `src/UpgradeConsole.psm1`: ingreso de datos e instaladores.
- `src/WorkflowDefinition.psm1`: etapas y dependencias estables.
- `src/WorkflowState.psm1`: máquina de estados, revisiones y bloqueo.
- `src/WorkflowConsole.psm1`: interfaz de coordinación y revisión manual.
- `src/DestinationPreparation.psm1`: comparación de perfiles y propuesta bloqueada.
- `src/SqlRestoreLab.psm1`: ensayo aislado con MOVE, CHECKDB y reporte.
- `src/SqlBackup.psm1`: creación y comprobación SQL de respaldos completos.
- `src/BackupPackage.psm1`: paquete y verificación de archivos sin restauración.
- `src/SqlInventory.psm1`: metadatos SQL mediante autenticación Windows y TLS.
- `src/XProtectInventory.psm1`: topología por API HTTPS, solo GET.
- `src/AdvancedInventory.psm1`: integra evidencias y errores.
- `src/Inventory.psm1`: recopilación de información local sin modificar servicios.
- `src/Planning.psm1`: validación de perfiles e instaladores, diseño de etapas y bloqueos.
- `src/Workspace.psm1`: carpetas de ejecución y escritura de resultados.
- `Start-Migration.ps1`: CLI y menú.
- `tests/`: pruebas sin infraestructura Milestone.
- `docs/`: arquitectura, hoja de ruta y convenciones.
- `.github/workflows/`: validación automática en Windows.

## Seguridad

No se recopilan contraseñas, claves privadas ni vídeo. El diagnóstico avanzado puede recopilar nombres, IDs y metadatos de cámaras y servidores. No se copian grabaciones ni se modifican servicios automáticamente. Los instaladores y la restauración con REPLACE solo se ejecutan en laboratorios desechables autorizados. La firma Authenticode y los hashes son evidencia preliminar, no certificación de compatibilidad. Un perfil parcial nunca autoriza una migración. Mantener la carpeta de trabajo en almacenamiento protegido con ACL restrictivas; no subirla a GitHub. El repositorio no debe contener datos de clientes, instaladores ni licencias.

Consultar [arquitectura](docs/ARCHITECTURE.md), [hoja de ruta](docs/ROADMAP.md) y [guía inicial](docs/USAGE.md).

## Estabilización (10A)
Consultar [diagnóstico de CI](docs/STABILIZATION.md). Las pruebas unitarias y el arranque CLI/WPF tienen trabajos separados; la distribución solo se construye y publica después de los controles requeridos. Los artefactos no sustituyen certificación de laboratorio.

La revisión 10A.2 corrige una colisión de ámbito del coordinador detectada durante el diagnóstico del timeout de fase 05. Consultar Actions del commit exacto para el resultado.

### Preview 0.9.1 — corrección de arranque
Los accesos directos usan lanzadores CMD para conservar errores y elegir PowerShell de 64 bits. No se cambian políticas de ejecución. Consultar docs/DISTRIBUTION.md para diagnosticar fallos de inicio.

### Preview 0.9.2 — seguimiento gráfico
Acciones de preparación/simulación desde Seguimiento, inventario HTTPS con token en memoria y validación de formularios. CI incluye interacción sintética WPF. Las operaciones reales de laboratorio siguen usando sus consolas. Pendiente validación de la nueva compilación y pruebas de Milestone.

La revisión 10C.2 de 0.9.2 incluye validación de formularios y evaluación gráfica de compatibilidad e intercambio. La primera prueba de interacción falló y la nueva revisión requiere CI antes de distribuir. Producción sigue bloqueada.

Revisión 10C.3: controles gráficos de ensayo y recuperación no destructiva; se mantienen instalación y restauración reales en consola. 0.9.2 sigue pendiente de validación de interacción WPF.

### Preview 0.9.3
Descubrimiento e instalación de ensayo desde GUI, preflight de SQL sin restaurar, evidencia de host/A/B reforzada. La distribución 0.9.2 pasó CI completo (ejecución 39); la nueva revisión necesita su propia validación. El procedimiento real sigue limitado a laboratorio.

### Preview 0.9.4
Respaldo SQL COPY_ONLY guiado desde GUI, selección explícita de bases, hashes de insumos, progreso por etapas y paquete verificado. Requiere host SQL local y CNF manual; excluye vídeo histórico. No certifica migración real.

### Preview 0.9.5
Restauración de ensayo guiada con preflight, hashes y atestación separada; no certifica vinculación SQL ni migración productiva. Comparaciones de topología rechazan coincidencias de estados desconocidos. Checklist 2024 R2 en docs/VALIDATION-CHECKLIST.md. 0.9.4 aprobó CI completo; 0.9.5 pendiente.

### Preview 0.9.6 — validación funcional de laboratorio
Start-LabValidation.ps1 exporta y evalúa resultados de operador ligados al coordinador revisado, con comprobaciones por grabador/cámara y archivos de evidencia SHA-256. Consultar docs/VALIDATION-CHECKLIST.md, sección 8. No certifica contenido ni histórico productivo. 0.9.5 aprobó CI completo; 0.9.6 pendiente de CI y ejecución real.

### Preview 0.9.8 — transición por lotes
Start-RecorderTransition.ps1 Plan/Status/Begin/Template/Record registra un ensayo manual de traslado de hardware con piloto y comprobaciones acumulativas. No mueve hardware, cambia roles ni retira el grabador. Consulte docs/ROLE-SWAP.md. 0.9.7 aprobó CI; 0.9.8 pendiente de validación.

### Preview 0.9.9 — diario de traslado gráfico
La pestaña Traslado por lotes reutiliza Start-RecorderTransition.ps1; no mueve hardware. CI de 0.9.8 aprobado, CI de 0.9.9 pendiente. Consulte docs/ROLE-SWAP.md.

### Preview 0.9.10 — editor de revisión de traslado
Comprobaciones por lote y cámara, adjuntos SHA-256 y borradores reabribles desde WPF. Registro definitivo separado. CI y laboratorio pendientes.

### Preview 0.9.11 — descubrimiento oficial de MoveHardware
Nuevo modo ProbeApi en Start-RecorderTransition.ps1: inventario vivo y anuncio de tarea REST mediante GET, informe ligado al lote pendiente. No ejecuta movimiento; revisión de laboratorio y CI pendientes. Véase docs/ROLE-SWAP.md.

### Preview 0.9.12 — contrato de envío y seguimiento
Simulación de envío con intención persistida, manejo de pérdida de respuesta y bloqueo de repetición; consulta real de tarea REST por GET desde lote piloto abierto. POST real deshabilitado; certificación pendiente. Consulte docs/ROLE-SWAP.md.

### Preview 0.9.13 — reconciliación de traslado
Diagnóstico CLI y WPF de lote interrumpido con comparación de topología parcial, captura preservada e informe SHA-256. No reintenta, revierte ni autoriza retiro. CI y laboratorio pendientes.

### Preview 0.9.14 — revisión de histórico
Plantilla y evaluación por cámara tras revisar todos los lotes, muestras anteriores/posteriores, retención, Evidence Lock y evidencias SHA-256. Solo CLI; no certifica cobertura ni permite retirar grabador. CI pendiente.

### Preview 0.9.15 — histórico gráfico antes/después
Referencia previa no sobrescribible, editor de evidencia y comparación posterior por cámara. No certifica intervalos, cobertura total ni retiro. CI pendiente.

### Preview 0.9.16 — auditoría integral 11A
Nuevo Start-IntegrationReview.ps1 correlaciona expediente de gestión, pruebas funcionales, diario de traslado y revisión histórica. Solo lectura de evidencias y escritura de informes; no ejecución de producción. GUI y laboratorio real pendientes.

### Preview 0.9.17 — panel central
Inicio integra navegación, consulta de diarios y auditoría integral con resultados y bloqueos. No ejecuta cambios productivos. CI pendiente.

### Preview 0.9.18 — integración automatizada
Job CI independiente de auditoría de extremo a extremo con evidencias sintéticas, casos negativos y worker de escritorio; distribución condicionada a sus resultados. Sin ejecución real de XProtect. CI pendiente.

### Preview 0.9.19 — piloto API experimental
CLI aislado para un único hardware con preflight, intención persistida, POST oficial candidato y seguimiento GET. No reintentos ni producción. Compatibilidad exacta y ensayo real pendientes; no usar en producción.

### Preview 0.9.20 — panel de piloto API
Interfaz de preflight y envío experimental único, seguimiento manual por ID persistido, sin reintentos. Solo laboratorio; CI y certificación real pendientes.

### Preview 0.9.21 — diario A/B
Start-RoleCutover.ps1 registra corte manual, compara servicios y topología, guarda evidencias y bloquea repetición. No cambia servicios ni SQL. CI y laboratorio pendientes.

### Preview 0.9.22 — interfaz de corte A/B
Panel gráfico de preparación, reconciliación y revisión de evidencias del cambio de roles. Operaciones externas siguen manuales. CI y laboratorio real pendientes.

### Preview 0.9.23 — revisión de actualización distribuida
Lista de componentes por GUID, comprobación de build registrado, requisitos y catálogo, informe y vista WPF. No habilita rutas no certificadas. Corrección de corte A/B pendiente de confirmación CI.

### Preview 0.9.24 — revisión posterior de actualización
Comparación de build, topología y almacenamiento observado, expediente funcional y diagnóstico de recuperación CLI/WPF. No autoriza upgrade ni rollback. CI pendiente.

### Preview 0.9.25 — expediente de aceptación en laboratorio
Start-LabAcceptance.ps1 genera plan y lista de 17/20 pruebas, verifica evidencias y registra fallos/pendientes. No realiza pruebas reales ni certifica producción. CI y ensayo real pendientes.

### Preview 0.9.26 — guía asistida A/B
Nuevo flujo manual de diez etapas con diario persistente y copia local verificada de paquete, integrado en WPF. No cambia servicios, SQL, grabadores ni licencias. La aprobación del operador no certifica ejecución. CI y ensayo real pendientes.

### Preview 0.9.27 — interfaz guiada
Numeración de pestañas, ayuda de campos con ejemplos, orden de pasos, flujo manual primero y módulos LAB al final. Se mantienen protecciones y estado de expedientes. CI pendiente.
