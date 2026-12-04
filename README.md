# Estándar de GitHub para mis repos públicos

Configuración mínima que lleva **todo repo público** mío. Objetivo: que nadie de fuera pueda meter código en `main` sin que yo lo revise, que no se filtren secretos y que Dependabot avise de lo importante sin inundarme de PRs.

> Comprobado contra la documentación de GitHub el 2026-12-04. GitHub cambia estas pantallas a menudo: si algo no cuadra, manda la doc.

**Atajo:** casi todo se aplica con [`apply.sh`](apply.sh):

```bash
./apply.sh chelomama-dev/<repo> <job-ci-1> <job-ci-2>   # p. ej. backend frontend
```

Después quedan solo los pasos manuales marcados con ✋ (secciones 3 y 7).

---

## 1. Modelo de amenazas (por qué esto y no más)

En un repo público personal, **nadie más que tú tiene permiso de escritura**. Un desconocido solo puede:

1. Abrir un PR desde un **fork**. Riesgo: que su código se ejecute en tu CI (robo de secretos, minería) o que tú lo mergees sin mirar.
2. Leer todo lo que subas. Riesgo: **secretos** en el historial (aunque los borres luego, siguen en git).
3. Atacarte por la **cadena de suministro**: una dependencia o una GitHub Action comprometida.

Y el riesgo propio: que **tú** (o un agente de IA con tu token) haga push directo a `main`, force-push o borre la rama.

Cada ajuste de abajo cierra uno de esos huecos.

---

## 2. Ruleset `protect-main` (Settings → Rules → Rulesets)

**Por qué rulesets y no "branch protection" clásica:** son el sustituto moderno, se pueden exportar/importar en JSON, se ven públicamente (transparencia para quien contribuya) y se pueden aplicar en bloque a toda una organización si algún día pasas tus repos a una org.

| Regla | Valor | Por qué |
|---|---|---|
| Target | rama por defecto (`~DEFAULT_BRANCH`) | Sigue valiendo si renombras `main`. |
| Bypass list | **vacía** | Ni tú ni un agente podéis saltárosla "por esta vez". |
| Restrict deletions | ✅ | Nadie borra `main`. |
| Block force pushes | ✅ | Nadie reescribe la historia. |
| Require linear history | ✅ | Historia limpia, un commit por PR. |
| Require signed commits | ✅ | Todo commit en `main` lleva firma verificada (ver abajo). |
| Require a pull request | ✅, **0 aprobaciones**, método permitido: **squash** | Todo pasa por PR. 0 aprobaciones porque GitHub no deja aprobar tu propio PR; si un día hay más gente, súbelo a 1. |
| Require status checks | tus jobs de CI, **"up to date" activado**, fuente: **GitHub Actions** | No se mergea nada en rojo ni sin probar contra el `main` actual. Fijar la fuente impide que otra app publique un check verde falso con el mismo nombre. |

### Sobre "commits verificados" — lo que hace y lo que no

- La regla comprueba los commits **que llegan a `main`**. Con squash merge, el commit lo crea GitHub y lo firma con su clave → siempre sale **Verified**. Los PRs de Dependabot también van firmados.
- **No** obliga a que un contribuidor externo firme sus commits en su fork: con squash eso da igual, porque su commit nunca llega tal cual a `main`.
- Lo que protege de verdad frente a externos es la combinación **PR obligatorio + tu revisión + aprobación de workflows de forks** (sección 5). La firma es una capa más, sobre todo contra pushes con un token robado.
- **Recomendado:** firma también tus commits locales con tu clave SSH (sale "Verified" en las ramas):

  ```bash
  git config --global gpg.format ssh
  git config --global user.signingkey ~/.ssh/id_ed25519.pub
  git config --global commit.gpgsign true
  # Y sube la misma clave en GitHub → Settings → SSH and GPG keys → New SSH key → tipo "Signing Key"
  ```

---

## 3. Dependabot sin ruido

Tres piezas distintas que se suelen confundir:

| Pieza | Qué hace | Dónde |
|---|---|---|
| **Dependabot alerts** | Te avisa si una dependencia tiene una vulnerabilidad conocida. No abre PRs. | Settings → Code security |
| **Security updates** | Abre PRs para arreglar alertas. | Settings → Code security, o reglas de auto-triage |
| **Version updates** | Abre PRs para subir versiones aunque no haya vulnerabilidad. | `.github/dependabot.yml` |

El aluvión de PRs viene casi siempre de las **version updates semanales** sin agrupar y de los **security updates activados para todas las severidades**.

### Configuración estándar

1. **Alerts: ON.** (lo hace `apply.sh`)
2. **"Dependabot security updates" a nivel repo: OFF.** (lo hace `apply.sh`). Si lo enciendes, abre PR para **todas** las alertas con parche, incluidas las de severidad baja.
3. ✋ **Regla de auto-triage** (Settings → Code security → Dependabot → Dependabot rules → New rule):
   - Target: `severity: critical, high`
   - Acción: **Open a pull request to resolve this alert**
   - Así solo las graves generan PR; el resto quedan como alerta para cuando tengas tiempo.
   - Mi recomendación es **high + critical**, no solo critical: muchas vulnerabilidades explotables en APIs web (SSRF, deserialización, DoS) salen como *high*. Si un mes te molesta, quita *high*.
   - **No** marques *Dismiss alerts* en esta regla: descartaría justo las alertas graves. *Dismiss* sirve para reglas de ruido (p. ej. severidad baja en dependencias de desarrollo).
   - Con cuenta personal la regla es **por repo**: hay que crearla en cada uno. Las reglas que se heredan en todos los repos (también en los nuevos) solo existen en **organizaciones**.
   - En la configuración de la cuenta (Settings → Code security), activa *Automatically enable for new repositories* solo para **Dependabot alerts** y el dependency graph. **No** para *security updates*: abrirían PRs para todas las severidades y te saltarías la regla.
4. **`dependabot.yml`** con version updates **mensuales y agrupadas** → máximo **1 PR por ecosistema al mes**:

```yaml
version: 2
updates:
  - package-ecosystem: nuget          # npm, pub, docker, github-actions...
    directory: /
    schedule:
      interval: monthly
    cooldown:
      default-days: 7                 # ignora versiones con menos de 7 días (las comprometidas se retiran rápido)
    open-pull-requests-limit: 1
    groups:
      all:
        applies-to: version-updates
        patterns: ["*"]
      security:
        applies-to: security-updates  # varias alertas a la vez = 1 PR
        patterns: ["*"]

  - package-ecosystem: github-actions # incluye siempre las Actions: también son dependencias
    directory: /
    schedule:
      interval: monthly
    cooldown:
      default-days: 7
    open-pull-requests-limit: 1
    groups:
      actions:
        patterns: ["*"]
```

- No uses `ignore` para silenciar: Dependabot también lo aplica a los security updates y podrías esconder un parche.
- El `cooldown` no retrasa los security updates.
- Si quieres **todavía menos**, pon `open-pull-requests-limit: 0` en un ecosistema: desactiva sus version updates y deja solo los de seguridad.

---

## 4. Merge y ramas (Settings → General → Pull Requests)

| Ajuste | Valor | Por qué |
|---|---|---|
| Allow squash merging | ✅, título = **PR title**, mensaje = **commit messages** | Un commit por PR en `main`, conservando los `Co-Authored-By`. |
| Allow merge commits / rebase merging | ❌ | Un solo método, el mismo que exige el ruleset. |
| Always suggest updating PR branches | ✅ | Botón "Update branch" cuando `main` avanza (necesario con checks "up to date"). |
| Automatically delete head branches | ✅ | No se acumulan ramas mergeadas en GitHub. |
| Allow auto-merge | ❌ | Que nada se mergee sin que lo mires. |
| Wiki / Projects | ❌ si no los usas | Menos superficie (la wiki de un repo público la puede editar cualquiera con cuenta si está abierta). |

---

## 5. GitHub Actions (Settings → Actions → General)

| Ajuste | Valor | Por qué |
|---|---|---|
| Workflow permissions | **Read repository contents** | El `GITHUB_TOKEN` es de solo lectura por defecto; cada workflow pide lo que necesite con `permissions:`. |
| Allow GitHub Actions to create and approve pull requests | ❌ | Un workflow comprometido no puede auto-aprobarse un PR. |
| Approval for running fork pull request workflows | **Require approval for all external contributors** | El código de un desconocido no corre en tu CI hasta que lo miras. El valor por defecto (solo *first-time contributors*) deja pasar a alguien tras un primer PR inofensivo. |

Y en los workflows:

- **Nunca** uses `pull_request_target` con checkout del código del PR: ejecuta código ajeno con tus secretos.
- Pon `permissions:` explícito a nivel workflow (`contents: read`) y amplía solo en el job que lo necesite.
- Los secretos de despliegue en **Environments** con protección (Settings → Environments), no como secretos de repo.
- Nivel extra (opcional): fijar Actions de terceros por SHA (`uses: owner/action@<sha> # v4`). Dependabot actualiza los SHA igual que los tags.

---

## 6. Secretos y vulnerabilidades (Settings → Code security)

| Ajuste | Valor | Por qué |
|---|---|---|
| Secret scanning | ✅ | Detecta claves subidas por error (gratis en repos públicos). |
| Push protection | ✅ | **Bloquea el push** si contiene un secreto conocido, antes de que llegue a GitHub. |
| Private vulnerability reporting | ✅ | Quien encuentre un fallo te lo cuenta en privado en vez de abrir un issue público. |
| `SECURITY.md` | En la raíz o en `.github/` | Dice cómo reportar (enlaza a *Report a vulnerability*). |

Si un secreto llega a subirse: **rótalo primero** (revocar en el proveedor), limpiar el historial después. Borrarlo del código no basta.

---

## 7. Checklist para un repo nuevo

1. Crear el repo con `main` como rama por defecto y CI con jobs de nombre estable (p. ej. `backend`, `frontend`, `build`).
2. Hacer al menos un push con el CI para que GitHub "conozca" los checks.
3. `./apply.sh chelomama-dev/<repo> <jobs-de-ci>`
4. ✋ Regla de auto-triage de Dependabot (high + critical → open PR).
5. Copiar `dependabot.yml` adaptando ecosistemas y directorios.
6. Añadir `SECURITY.md` y `.gitignore` con `.env`, claves y config local.
7. Comprobar: `gh api repos/chelomama-dev/<repo>/rulesets` y abrir un PR de prueba.

### Estado de mis repos

La regla de auto-triage de Dependabot (✋) se crea a mano en cada repo.

| Repo | Visibilidad | Estándar aplicado |
|---|---|---|
| yuzuy | pública | ✅ 2026-12-04 |
| portfolio | pública | ✅ 2026-12-04 |
| peary | pública | ✅ 2026-12-04 |
| plumy | pública | ✅ 2026-12-04 |
| finances-hub | pública | ✅ 2026-12-04 |
| AppClientesEstadistica | pública | ☐ |
| github-standard | pública | ✅ 2026-12-04 (sin CI) |

---

## Fuentes

- [Rulesets: available rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
- [Dependabot options reference (cooldown, groups, `applies-to`)](https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-options-reference)
- [Dependabot auto-triage rules](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/manage-your-dependency-security/auto-triage-dependabot-alerts)
- [Dependabot security updates](https://docs.github.com/en/code-security/concepts/supply-chain-security/dependabot-security-updates)
