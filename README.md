<div align="center">

<h1 align="center">
Control App
</h1>

<p align="center">
<img src="https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white">
<img src="https://img.shields.io/badge/Supabase-3ECF8E?style=flat-square&logo=supabase&logoColor=white">
<img src="https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white">
<img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square">
</p>

</div>
<p align="center"><b>Control App — Sistema Multi-dispositivo de Inventario, Mini-POS y Finanzas.</b></p>

<p align="center">
<img src="assets/preview.jpeg" alt="Preview de la App" width="100%" />
</p>

Aplicación móvil construida con **Flutter** y **Supabase (PostgreSQL)** para la gestión operativa y financiera de microempresas y comercios en tiempo real.
Diseñada como plantilla base limpia, escalable y multi-dispositivo, permite que operadores de caja y administradores trabajen simultáneamente sobre el mismo negocio con sincronización instantánea y control de acceso basado en roles.

---

## Características Principales

* **Autenticación y Roles (`admin` / `worker`):** Inicio de sesión con Supabase Auth y perfiles vinculados automáticamente mediante triggers de PostgreSQL. Los operadores tienen acceso ágil a ventas e inventario, mientras que los administradores desbloquean el panel financiero y la gestión de egresos.
* **Dashboard Ejecutivo (`HomeScreen`):** Visualización de sesión activa, rol del usuario, KPIs del día (ventas totales, facturas emitidas y alertas de stock bajo), accesos directos y actividad reciente desplegable.
* **Control de Inventario (`InventoryScreen`):** Catálogo en tiempo real con búsqueda, filtros de stock, precios de costo y venta, creación y edición de productos.
* **Punto de Venta / Mini-POS (`PosScreen`):** Facturación rápida en mostrador con carrito dinámico, validación de stock disponible, asignación automática de clientes (`Cliente 1`, `Cliente 2`...) y múltiples métodos de pago.
* **Panel Financiero (`FinanceScreen`):** Balance consolidado por período (Hoy, Esta Semana, Este Mes) con cálculo de ingresos, egresos operativos, ganancia estimada, desglose por método de pago y productos más vendidos.
* **Integridad Atómica y Seguridad:** Procesamiento de ventas mediante función RPC `process_sale` (`SECURITY DEFINER`) con bloqueo de filas (`FOR UPDATE`) para evitar sobreventa de stock y políticas **Row Level Security (RLS)** activas en todas las tablas.

---

## Stack Tecnológico

* **Frontend:** Flutter & Dart (Material Design 3, temas claro y oscuro adaptativos).
* **Backend as a Service (BaaS):** Supabase (`supabase_flutter`).
* **Base de Datos:** PostgreSQL con funciones PL/pgSQL, secuencias, triggers y RLS.
* **Inyección de Configuración:** Variables en tiempo de compilación mediante `--dart-define` (sin credenciales expuestas en el código fuente).

---

## Estructura del Proyecto

```text
control_app/
├── lib/
│   ├── config/
│   │   └── theme.dart               # Configuración de temas Material 3 (Claro / Oscuro)
│   ├── models/
│   │   └── navigation_model.dart    # Control de pestañas y visibilidad por rol
│   ├── screens/
│   │   ├── login_screen.dart        # Autenticación con Supabase Auth
│   │   ├── home_screen.dart         # Dashboard principal y KPIs diarios
│   │   ├── inventory_screen.dart    # Gestión de catálogo y existencias
│   │   ├── pos_screen.dart          # Caja / Mini-POS y facturación rápida
│   │   └── finance_screen.dart      # Reportes financieros y egresos (Solo Admin)
│   └── main.dart                    # Punto de entrada y AuthGate reactivo
├── supabase/
│   └── schema.sql                   # Script SQL completo (tablas, RPC, triggers y RLS)
├── .vscode/
│   └── launch.example.json          # Plantilla de configuración para VS Code
└── LICENSE                          # Licencia MIT
```

---

## Guía de Instalación y Ejecución

### 1. Requisitos previos
* Flutter SDK (`3.x` o superior) instalado y configurado.
* Una cuenta gratuita en [Supabase](https://supabase.com).

### 2. Configurar la Base de Datos en Supabase
1. Crea un nuevo proyecto en Supabase.
2. Ve a **SQL Editor > New query**, copia todo el contenido de [`supabase/schema.sql`](supabase/schema.sql) y presiona **Run**.
3. En **Authentication > Users**, crea tus usuarios de prueba. Por defecto se registran en `public.profiles` con rol `worker`; cambia manualmente el campo `role` a `admin` para la cuenta administradora.
4. Copia tu **Project URL** y **Publishable Key** desde **Settings > API**.

### 3. Configurar el Proyecto en Local
1. Clona este repositorio:
   ```bash
   git clone https://github.com/7sak/flutter-control_app.git
   cd control_app
   ```
2. Instala las dependencias:
   ```bash
   flutter pub get
   ```
3. Configura tus variables de entorno (elige una opción):
   * **En VS Code:** Copia `.vscode/launch.example.json` como `.vscode/launch.json`, coloca tus credenciales reales de Supabase y ejecuta la app con `F5`.
   * **Desde terminal:**
     ```bash
     flutter run \
       --dart-define=SUPABASE_URL="https://tu-proyecto.supabase.co" \
       --dart-define=SUPABASE_ANON_KEY="tu-publishable-key-aqui"
     ```

---

## Compilar APK de Lanzamiento (Release)

Para generar el instalador Android inyectando las credenciales de producción:

```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL="https://tu-proyecto.supabase.co" \
  --dart-define=SUPABASE_ANON_KEY="tu-publishable-key-aqui"
```

El archivo generado quedará disponible en `build/app/outputs/flutter-apk/app-release.apk`.

---

## Licencia

Este proyecto está distribuido bajo la **Licencia MIT**. Consulta el archivo [`LICENSE`](LICENSE) para más detalles.

Desarrollado por **Ruben Vivas (ISK Software)**.