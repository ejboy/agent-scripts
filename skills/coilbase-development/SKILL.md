---
name: coilbase-development
description: Build or extend Java applications using CoilBase and Jdbi. Use for new CoilBase projects, REST APIs, repositories, services, explicit transactions, constructor wiring, and application tests. Prefer Avaje Jex for new HTTP applications unless another host is requested.
---

# CoilBase application development

Follow project instructions and work within the requested application scope.
This experimental skill helps consume CoilBase, not modify the framework.
It requires no Agent Scripts commands.

## Establish the application baseline

Read the [CoilBase README](https://github.com/PVRLabs/coilbase) and
[Getting Started](https://github.com/PVRLabs/coilbase/blob/main/docs/getting-started.md).
Use the [Hello CoilBase example](https://github.com/PVRLabs/coilbase/tree/main/examples/hello-coilbase)
as the reference for wiring, packaging and tests. If RepoLink is available,
use `repolink get coilbase` to locate a registered checkout. Use that checkout
when it matches the application's CoilBase version. Otherwise, use the
published references for the target release. Check the application's Java,
HTTP host and database versions against the documentation and API sources.
Do not invent APIs or silently upgrade dependencies.

For new projects, use the documented PVR Labs Maven repository and released
artifacts under `xyz.pvrlabs`. Core supports Java 17+; the Jex module supports
Java 21+ and includes Core. Verify these requirements for the chosen release.
Use Jex for a new HTTP application unless the user chooses another host.
Preserve existing build tools, HTTP hosts and databases when extending an
application. Read the [framework integrations](https://github.com/PVRLabs/coilbase/blob/main/docs/framework-integrations.md)
guide when using another HTTP host.

For migrations from Spring Boot or JPA/Hibernate, use the appropriate
`coilbase-spring-migration` or `coilbase-jpa-migration` skill instead when available.

## Implement the smallest useful application

- Use ordinary Java classes and explicit constructor wiring. Controllers
  handle HTTP, services own business operations, and repositories handle SQL.
  Keep business logic independent of the HTTP host. With Jex, follow the
  documented Avaje HTTP controller and generated route registration pattern,
  or use native Jex routes when appropriate. Do not introduce a DI container.
- Configure the datasource and schema explicitly. Use a shared
  `RepositoryContext`, bound SQL parameters and Jdbi row mapping. Use
  `SqlStatement` overrides only when dialect differences require them.
  Consult [database configuration](https://github.com/PVRLabs/coilbase/blob/main/docs/database-configuration.md).
- Put transaction boundaries around complete business operations using
  `db.transactional`. Nested participation requires the same context and
  thread. Do not assume independent nested commits or savepoints. Escaping
  failures roll back; caught failures may require `markRollbackOnly()`.
  Consume results within callbacks and do not leak handles or lazy results.
- Follow documented startup, datasource ownership and shutdown contracts.
  Use existing error handling hooks and typed exception mappings; do not
  create parallel infrastructure or expose internal exception details.
  Keep configuration and secrets explicit and out of source control.
- Add integrations only when requested or needed by the application.
  Consult the [StatLite guide](https://github.com/PVRLabs/coilbase/blob/main/docs/statlite-monitoring.md)
  for monitoring or the [LangChain4j guide](https://github.com/PVRLabs/coilbase/blob/main/docs/langchain4j.md)
  for AI features. Neither is a required application dependency.

For a larger example, consult relevant parts of
[CoilBase PetClinic](https://github.com/ejboy/coilbase-petclinic).
Do not copy its application-specific decisions as framework requirements.
If documentation is unavailable, report the gap and use verified local
sources rather than guessing.

## Verify and report

Use the application's normal build and test commands (for a Maven application,
typically `mvn verify`). Prefer focused tests with disposable data; H2 is
useful for fast local checks but does not establish PostgreSQL or other
database compatibility. Check the actual target database when its behavior
matters. Exercise HTTP success and errors, persisted changes, rollback after
a partial write, and startup/shutdown where relevant. Verify the packaged
application when deployment or packaging changes.

Report changed files, how to run the application, commands actually executed,
test outcomes, and unverified assumptions. Do not claim Native Image or
database compatibility without relevant evidence.
