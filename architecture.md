---
id: saas-multi-tenant-architecture
type: architecture-design
status: active
title: SaaS Multi-tenant Architecture
depends-on: [saas-multi-tenant-base]
---

# SaaS Multi-tenant Architecture

Topología del núcleo SaaS, decisiones transversales e invariantes de aislamiento entre organizaciones. Construido sobre Ruby on Rails API mode + SQLite (desarrollo).

## Overview

Un núcleo Rails (modo API) que aloja varios productos/servicios sobre una misma base de datos compartida, separando a las organizaciones por `organization_id` indexado. El objetivo es que cualquier recurso de negocio pertenezca a una organización y que ninguna petición autenticada pueda salir de su organización activa sin una comprobación explícita de membresía.

El producto al que da soporte está especificado en `goal-and-requirements.md` (id `saas-multi-tenant-base`): identidad con membresías por organización, RBAC centralizado, planes/límites por org, auditoría básica y configuración por org.

## Stack y decisiones

* **Desarrollo:** Ruby on Rails (API mode) + SQLite.
* **Producción recomendada:** PostgreSQL + Row-Level Security (RLS) como red de seguridad sobre el filtrado por `organization_id` en la aplicación.
* **Motor de plantillas:** JSON vía serializadores inline en controladores (sin vistas server-renderizadas; es una API).
* **Autenticación:** sesiones con cookie (`ActionDispatch::Session::CookieStore`) + `has_secure_password` (`bcrypt`). El token/sesión resuelve al usuario global, nunca a una organización directamente.

## Capas y responsabilidades

Cada capa tiene una sola razón de cambio y conoce solo a la capa inmediatamente inferior:

1. **API / Controllers:** resuelven el contexto de organización de la petición, autorizan y delegan a modelos. No contienen lógica de negocio ni filtros de datos a mano.
2. **Models:** exponen consultas que **siempre** están acotadas al `organization_id` del contexto activo. Nunca devuelven registros de otra organización.

(Nota: en esta primera versión no se usaron servicios/PORO separados; la lógica de dominio vive en los modelos. Si el núcleo crece, se extraerá a servicios.)

## Modelo de datos core

Tablas del núcleo (no inventario, solo las que portan una decisión de arquitectura):

* `users` — identidad global (email, `password_digest`). Un usuario pertenece a cero o más organizaciones.
* `organizations` — una organización/tenant (nombre, `slug` único, zona horaria, `deleted_at` para soft delete).
* `memberships` — une `user_id` + `organization_id` + `role` (`owner`, `admin`, `member`, `viewer`) + `state` (`active`, `suspended`). Índice único en `(user_id, organization_id)` para evitar dos membresías activas del mismo usuario en una misma organización. El rol vive aquí, nunca en `users`.
* `invitations` — `organization_id`, `email`, `role`, `token` único, `expires_at`, `accepted_at`, `invited_by_id` (FK a `users`).
* `audit_logs` — `actor_id` (FK a `users`), `organization_id` (FK a `organizations`), `action`, `metadata` (JSON), `created_at`. Registra quién hizo qué, cuándo y en qué organización.
* `projects` — `name`, `description`, `status` (`active`/`archived`), `organization_id` (FK indexado), `deleted_at`. Ejemplo de módulo de producto que hereda el aislamiento del núcleo.
* `organization_settings` — `organization_id` (FK indexado), `key` (string, único por organización), `value` (text/JSON), `value_type` (string, boolean, integer, float, json), `deleted_at`. Catálogo tipado de 10 settings predefinidos (display_name, timezone, locale, currency, branding, webhooks, features).

Toda tabla de negocio de un módulo de producto lleva `organization_id` indexado y una foránea a `organizations`.

## Resolución del contexto de organización

Cada petición autenticada resuelve una organización activa antes de tocar cualquier recurso de negocio:

* Por sesión (`session[:organization_id]`), seteada vía endpoint `POST /organizations/:id/switch`.
* El contexto resuelto se valida contra `memberships.active`: si el usuario no pertenece a esa organización, la petición se rechaza (`403`).
* El `organization_id` resuelto se expone como `Current.organization` (vía `ActiveSupport::CurrentAttributes`) para que modelos y controllers lo consuman sin recibirlo del body o query.

Endpoints del núcleo implementados:

* `POST /registrations` — crear usuario (sin auth previa).
* `POST /sessions`, `DELETE /sessions` — login/logout.
* `GET /organizations` — listar organizaciones del usuario actual (con rol).
* `POST /organizations` — crear (creador = `owner` automático).
* `GET /organizations/:id`, `PATCH /organizations/:id`, `DELETE /organizations/:id` — detalle, actualizar, soft delete.
* `POST /organizations/:id/switch` — cambiar organización activa (guarda en sesión).
* `GET /organizations/:id/memberships` — listar miembros.
* `PATCH /organizations/:id/memberships/:id` — cambiar rol o estado (suspender/reactivar).
* `DELETE /organizations/:id/memberships/:id` — expulsar (soft delete de la membresía).
* `POST /organizations/:id/leave` — abandonar organización.
* `POST /organizations/:id/transfer_ownership` — transferir `owner` a otro `admin`.
* `POST /organizations/:id/invitations` — invitar miembro por email (owner/admin).
* `GET /organizations/:id/invitations` — listar invitaciones pendientes.
* `DELETE /organizations/:id/invitations/:id` — revocar invitación.
* `POST /invitations/:token/accept` — aceptar invitación (crea membresía si ya tiene cuenta).

# Configuración por organización

* `GET /organizations/:id/settings` — listar settings con valores, tipos, defaults y descripción.
* `GET /organizations/:id/settings/:key` — detalle de un setting específico.
* `PATCH /organizations/:id/settings/:key` — actualizar setting (validando tipo y catálogo, solo owner/admin).
* `POST /organizations/:id/settings/:key/reset` — restablecer a default (o eliminar si no tiene default).

# Proyectos (módulo de producto)

* `GET /projects` — listar proyectos de la organización activa.
* `POST /projects` — crear proyecto (creador debe ser owner/admin).
* `GET /projects/:id` — detalle de proyecto de la organización activa.
* `PATCH /projects/:id` — actualizar proyecto (solo owner/admin).
* `DELETE /projects/:id` — soft delete de proyecto (solo owner/admin).

## RBAC y autorización

Un único punto de decisión: `can?(member, "acción:recurso")` donde `member` es la membresía del usuario en la organización activa.

* Las acciones y recursos se definen como permisos nombrados (ej. `projects:create`, `billing:manage`, `members:invite`).
* Cada rol (`owner`, `admin`, `member`, `viewer`) tiene un conjunto de permisos.
* `Membership#can_manage?(other)` implementa la jerarquía: owner puede gestionar member/admin (si hay múltiples owners), admin puede gestionar member, nadie puede gestionarse a sí mismo ni a alguien con rol superior.

## Aislamiento de datos (contrato de la capa de acceso)

Invariante del núcleo: **nunca se confía en un `organization_id` proveniente del body, query o params sin validar membresía.**

* Los controllers nunca reciben `organization_id` del cliente para lecturas; se deriva siempre de `Current.organization`.
* Escrituras asignan `organization_id` automáticamente desde el contexto; el cliente no puede sobrescribirlo.
* Búsquedas por `id` solos están prohibidas en el núcleo; siempre van con `organization_id` o pasan por un repositorio que lo imponga.
* En producción (PostgreSQL + RLS), políticas de filas replican el mismo filtro como segunda capa de defensa.

## Auditoría

Cada mutación de un recurso de negocio deja un registro en `audit_logs` con `actor_id` (usuario que actuó), `organization_id` (organización activa), `action` (create/update/destroy o acción de dominio como `transfer_ownership`, `cambiar_rol`, `suspender_miembro`, `aceptar_invitacion`), `metadata` (cambios relevantes en JSON) y `created_at`. El actor y la organización se toman del contexto de petición, nunca del cuerpo de la petición.

**Modelos auditados:** `Organization` (create, update, soft_delete), `Membership` (create, update, destroy), `OrganizationSetting` (create, update, destroy), `Project` (create, update, soft_delete). Las acciones de dominio específicas (`transfer_ownership`, `aceptar_invitacion`, `cambiar_rol`, `suspender_miembro`, `reactivar_miembro`) se registran explícitamente desde los controladores.

**Endpoints relacionados:** `audit_logs` es de solo lectura interna; no tiene endpoints públicos en esta versión.

## Configuración por organización

`organization_settings` queda pendiente de implementar; lista en el modelo de datos pero sin uso todavía.

## Límites del núcleo (qué no pertenece aquí)

El núcleo no resuelve:

* **Billing complejo / pasarela de pagos:** se deja la abstracción de `plan` / `entitlements` en `organizations`; la integración con el proveedor de pagos se añade cuando se definan planes reales.
* **Base de datos por organización o esquemas separados:** fuera de alcance inicial; se evalúa solo si el costo operativo de la BD compartida lo justifica.
* **Lógica de dominio de producto específico:** cada módulo de producto vive fuera del núcleo y depende de él a través de las capas definidas.
