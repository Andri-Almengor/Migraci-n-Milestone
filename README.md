# DMS XProtect Migration Manager

Herramienta interna de DMS para preparar migraciones y actualizaciones de Milestone XProtect en Windows Server.

**Estado: fase 01 — diagnóstico y planificación. No ejecuta instalaciones, respaldos SQL ni cambios en Milestone.**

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

## Estructura

- `src/Inventory.psm1`: recopilación de información local sin modificar servicios.
- `src/Planning.psm1`: validación de perfiles e instaladores, diseño de etapas y bloqueos.
- `src/Workspace.psm1`: carpetas de ejecución y escritura de resultados.
- `Start-Migration.ps1`: CLI y menú.
- `tests/`: pruebas sin infraestructura Milestone.
- `docs/`: arquitectura, hoja de ruta y convenciones.
- `.github/workflows/`: validación automática en Windows.

## Seguridad

No se recopilan contraseñas, claves privadas ni datos de cámaras. No se copian grabaciones, no se modifican servicios y no se ejecutan instaladores. La firma Authenticode y los hashes son evidencia preliminar, no certificación de compatibilidad. Un perfil parcial nunca autoriza una migración. Mantener la carpeta de trabajo en almacenamiento protegido con ACL restrictivas; no subirla a GitHub. El repositorio no debe contener datos de clientes, instaladores ni licencias.

Consultar [arquitectura](docs/ARCHITECTURE.md), [hoja de ruta](docs/ROADMAP.md) y [guía inicial](docs/USAGE.md).
