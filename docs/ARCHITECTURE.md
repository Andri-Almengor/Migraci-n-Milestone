# Arquitectura

## Decisión inicial
PowerShell 5.1 para el adaptador de Windows por disponibilidad en servidores; una futura UI .NET/WPF puede consumir contratos JSON o invocar el motor. No mezclar la UI con acciones de sistema. La versión inicial no exige Python ni módulos SQL externos.

## Límites
- Inventory: sondas de solo lectura y evidencia explícita. Un rol detectado por nombre de servicio/producto no confirma edición, compilación ni topología.
- Planning: evidencia de instaladores, propuesta y bloqueos. No contiene comandos ejecutables de instalación.
- Workspace: resultados independientes, sin reemplazar informes anteriores. El operador debe usar un directorio con ACL adecuadas.
- Próximos módulos: adaptadores XProtect/SQL, motor persistente de pasos, ejecución controlada, rollback, UI, empaquetado.

## Contrato del motor futuro
Cada paso tiene ID estable, versión del adaptador, precondiciones, riesgo, evidencia, acción, verificación posterior y recuperación. Estados: pending, blocked, awaiting-manual, running, succeeded, failed, recovery-required. Guardar el estado de forma atómica; después de reinicio reconciliar el estado real antes de reintentar. No marcar como completado por simple código de salida.

## Topología e identidad
Separar servidor de gestión, servidor SQL y grabadores. Modelar roles coexistentes, almacenamiento local/remoto, cuentas de servicio, certificados, plugins, rutas y diferencias de versión. No copiar indiscriminadamente credenciales, registro, certificados privados ni IDs. En el intercambio A/B, conservar el grabador B hasta que exista una estrategia verificada para su histórico. No iniciar dos grabadores con ID idéntico.

## Compatibilidad
Un manifiesto futuro por edición, versión y build debe registrar documentación, parámetros admitidos, requisitos Windows/SQL, ruta de actualización, parches, componentes retirados y pruebas de laboratorio. Una versión desconocida bloquea acciones. ISO requiere inspección de su contenido firmado; nombre de archivo y firma válida no demuestran identidad ni compatibilidad.

## Fuentes iniciales
- [Moving the management server, 2026 R1](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r1/en/moving-the-management-server)
- [Custom installation, 2026 R2](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/install-some-system-components--custom-option-)
- [Silent installation, 2026 R1](https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r1/en/installing-silently-through-a-command-line-shell)
- [Server components, 2026 R2](https://doc.milestonesys.com/xprotect/xprotect-system-architecture-guide/2026r2/en/server-components)

Las fuentes son referencias de diseño, no una matriz de compatibilidad validada.

## Adaptadores fase 02
SQL: ADO.NET integrado, TLS con validación de certificado, consultas fijas a vistas de catálogo, sin consultar tablas internas XProtect. La visibilidad depende de permisos. XProtect: REST HTTPS con token temporal de operador, GET sin redirecciones, proyección de campos permitidos y jerarquía de grabadores/hardware/cámaras/almacenamiento. No usar resultados como prueba de cobertura completa. El contrato schema-1 conserva campos previos y añade advancedProbes y advancedStatus.

## Adaptadores fase 03
SqlBackup implementa backup full COPY_ONLY, encabezado y VERIFYONLY con parámetros ADO.NET y selección expresa. BackupPackage copia perfil y CNF, construye manifiesto y verifica integridad; solo archivos planos permitidos, sin extracción de archivos ni sobrescritura. La identidad del SQL físico debe corresponder al host actual. El paquete es material sensible y no prueba autenticidad ni restaurabilidad. La acción requiere aprobación expresa por consola.

## Adaptadores fase 04
DestinationPreparation compara evidencia observada sin convertirla en configuración ejecutable. SqlRestoreLab valida paquete contra hash de manifiesto recibido por canal confiable, requiere tercero local SQL vacío y sin servicios XProtect, genera nombres y MOVE únicos y conserva reportes de ensayo. No permite REPLACE ni eliminación. El aislamiento real es requisito del operador; la restauración de ensayo no certifica migración XProtect.

## Adaptadores fase 05
WorkflowDefinition define IDs y dependencias; WorkflowState persiste revisiones encadenadas y controla concurrencia mediante handle exclusivo y revisión esperada. WorkflowConsole solicita atestaciones manuales y muestra el siguiente paso. No despacha acciones externas: Preparación bloquea producción y Simulación no puede crear aprobaciones reales. Los checkpoints son etiquetas; no son snapshots. Mantener esquema y definición compatibles con revisiones existentes; una modificación incompatible necesita migración de esquema explícita.

## Adaptadores fase 06
UpgradeCompatibility resuelve rutas dirigidas por transiciones documentadas y evalúa requisitos por edición/release. UpgradeConsole obtiene evidencia del instalador sin ejecutarlo; la versión declarada y la firma no demuestran identidad. El catálogo es código de configuración revisable, no un permiso. Requisitos mayores listados no prueban compatibilidad de builds, SQL entre versiones, parches ni infraestructura completa.

## Adaptadores fase 07
RoleSwap compara topología observada de un sitio único mediante GUID, no nombres de cámara. Los resultados son evidencia parcial de configuración, no pruebas de video. RoleSwapConsole genera JSON y CSV con comprobaciones manuales pendientes. No se altera identidad, almacenamiento ni configuración. Mantener el grabador B y su histórico hasta decisión aprobada; la estrategia de exportación no implica histórico integrado.

## Adaptador gráfico fase 08
Desktop.psm1 carga MainWindow.xaml, mantiene una sola operación activa y consume DesktopTasks.ps1 por runspace independiente. La interfaz no reimplementa las reglas del motor. Las operaciones que requieren entradas manuales especializadas se abren en el CLI con modos fijos y no reciben secretos ni argumentos controlados por texto libre. El ZIP se arma desde una lista de rutas de código y documentación, sin copiar workspace ni instaladores. La fase 09 debe conectar adaptadores reales con el coordinador antes de aprobar producción.

## Integración fase 09A
Integration correlaciona salidas de módulos existentes mediante hashes y cobertura de bases. No modifica el estado del coordinador ni sustituye revisión humana. InstallerDiscovery solicita una única opción documentada al EXE verificado en laboratorio; no interpreta valores secretos ni lanza instalación. El hash esperado y el aislamiento se confirman fuera del programa. Registrar intención antes de ejecutar; una interrupción no prueba ausencia de efectos.

## Instalación fase 09B
InstallerConfiguration valida estructura y claves únicas del XML oficial, con rechazo de credenciales detectadas. InstallerLab solo contempla instalación nueva en host de laboratorio limpio, con aprobación del operador, firma y hashes; registra intención y consume descubrimiento antes de ejecutar. Observación posterior no equivale a validación funcional. No se habilita actualización ni producción; aislamiento, snapshot y valores reales son requisitos humanos.

## Restauración fase 09C
ManagementRestoreLab limita la sobrescritura al laboratorio separado, recién instalado, con instancia local confirmada y base Surveillance de dos archivos. Exige respaldo previo, evidencia de instalación y controles de identidad, sesiones y servicios. No fuerza desconexiones, no inicia servicios ni restaura CNF. ManagementValidation compara topología observada y conserva validaciones funcionales pendientes. Las operaciones son de ensayo no certificadas.

## Actualización e intercambio fase 09D
UpgradeRehearsal exige una arista oficial explícita, evidencia de restauración/validación, respaldo nuevo y ejecución interactiva en laboratorio. El catálogo distribuido no contiene aristas. RecorderTransition evalúa lotes y detecta cambios de dispositivos ajenos; no modifica la configuración. No inferir éxito por código de salida ni equivalencia de GUID.

## Coordinación fase 09E
LabCoordinator y LabCoordinatorConsole mantienen un flujo aislado separado de WorkflowState. La configuración fija hashes de entradas; los resultados de módulos se vinculan al siguiente paso mediante rutas locales dentro de la carpeta del ensayo y hashes. Bloqueo exclusivo por carpeta, intención antes de efectos, revisión humana de cada resultado y abandono explícito ante incertidumbre. No se guarda licencia ni valores XML en el diario. La UI consulta estado en runspace y abre consola con modo fijo. No hay bloqueo global entre carpetas ni coordinación con operaciones CLI independientes; el operador debe usar una sola VM/flujo a la vez.

## Distribución fase 09F
El ZIP se genera desde allowlist explícita con payload-manifest.json y SHA-256 externo. El EXE se construye desde ZIP local del mismo build, tras verificar su contenido; Inno Setup solo copia archivos y accesos directos. No inicia servicios ni modifica XProtect, SQL o políticas de Windows. Datos de usuario fuera de Program Files. La prueba de distribución se ejecuta en runner Windows desechable y verifica instalación, imports, XAML, desinstalación y un archivo externo. No sustituye validación interactiva ni pruebas funcionales de Milestone.
