---
id: saas-multi-tenant-base
type: goal-and-requirements
status: active
title: SaaS Multi-tenant Base
---

# SaaS Multi-tenant Base

Plantilla base SaaS multi-inquilino con aislamiento por `organization_id`, identidad global con membresías por organización, RBAC centralizado, auditoría y configuración por tenant.

## Overview

Una base reutilizable para lanzar varios productos o servicios sobre un mismo núcleo, sin sobreingenierizar desde el día uno pero con los límites entre organizaciones bien cimentados. Parte del modelo **BD compartida + `organization_id`** (recomendado para empezar) con aislamiento reforzado en dos capas: middleware/repositorio de la aplicación (obligando el contexto de organización) y, en PostgreSQL, Row-Level Security (RLS) como red de seguridad.

Nota de stack: el desarrollo inicial usa **SQLite**, que no tiene RLS nativo equivalente. PostgreSQL + RLS es la recomendación para entorno de producción con multi-tenant real.

## Problem

Al lanzar múltiples productos sobre un mismo núcleo, el riesgo principal es la fuga de datos entre organizaciones (el tenant A leyendo, modificando o borrando recursos del tenant B) y la falta de un núcleo común que obligue a duplicar autenticación, membresías, roles y auditoría en cada producto nuevo.

## Capabilities

Solo lo que la plantilla es inútil sin tener:

* **Identidad y membresías:** un usuario global pertenece a varias organizaciones, cada una con su propio rol (`owner`, `admin`, `member`, `viewer`). El rol vive en la membresía de la organización, no directamente en el usuario.
* **Resolución de contexto de organización:** cada petición autenticada resuelve explícitamente qué organización está activa (subdominio `acme.tuapp.com`, path `/orgs/acme/...`, header o sesión) y valida que el usuario pertenezca a ella.
* **RBAC / permisos centralizados:** un único punto de autorización (`can(member, "billing:manage")` o `can(member, "projects:create")`) en lugar de esparcir comprobaciones de rol por controladores o vistas.
* **Planes, límites y funciones por organización:** suscripciones, cuotas, límites de asientos y módulos activos vinculados a la organización, no al usuario individual.
* **Auditoría básica:** registro de quién hizo qué, cuándo y en qué organización (`actor_id`, `organization_id`, `action`, `metadata`, `timestamp`).
* **Configuración por organización:** nombre, zona horaria, preferencias, webhooks y branding.
* **Aislamiento de datos en la capa de acceso:** los repositorios exigen siempre un `organizationId`/`orgContext`; nunca se confía en un `organization_id` suelto del body o query sin validar membresía.

## Non-Goals

Excluidos por decisión expresa:

* **Billing complejo / pasarela de pagos:** se deja una interfaz de `plan` / `entitlements` lista en la organización, pero la pasarela se conecta cuando se definan los planes reales.
* **Base de datos por organización o esquemas separados:** se empieza con BD compartida + `organization_id`; se evalúa migración solo si el costo operativo lo justifica.
* **Aislación física completa:** cada organización con su propia base de datos está fuera de alcance inicial.

## Tech Notes

* Stack: Ruby on Rails (modo API) + SQLite para desarrollo.
* Para producción con multi-tenant real: PostgreSQL + RLS (Row-Level Security).
* El modelo de datos grava `organization_id` indexado en todas las tablas de negocio; las foráneas a organizaciones se validan en el repositorio, no solo en el controlador.
