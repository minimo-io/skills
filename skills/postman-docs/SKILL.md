---
name: postman-docs
description: Create, document, extend, and maintain Postman API collections using the API repository as the source of truth. Use when asked to add API endpoints or documentation/examples to Postman.
---

# Postman API documentation

Create and maintain clear, accurate Postman collections for the API the user
specifies. Work across API repositories; do not assume every API belongs to
Cubiq or shares its conventions.

## Scope and safety

- Follow the target API repository's `AGENTS.md` and project documentation.
- Use the API source as the authority for routes, validation, auth, response
  shapes, and status codes. Do not infer contracts from route names alone.
- This workflow updates Postman collections. Do not change source code,
  Swagger/OpenAPI files, Postman API specs, environments, mocks, monitors, or
  published documentation unless the user specifically requests that scope.
- Never put real credentials, tokens, customer data, or production secrets in
  shared collections or saved examples. Use variables for configurable values
  and obviously fake placeholders for examples.
- Do not send requests, run collections, or create live resources as a way to
  document them. A request definition is not authorization to execute it.
- Call out requests with side effects (for example, creating credentials,
  issuing payments, deleting data, or shipping orders). Define them only within
  the requested scope; do not run them without explicit authorization.
- Do not publish or share collection documentation outside the selected
  workspace unless asked.

## Understand the request

Determine whether the user wants to:

- create a collection for an API;
- add an API area or endpoints to an existing collection; or
- revise existing requests, descriptions, or examples.

Use the collection as the default Postman deliverable. If the user explicitly
asks for an API definition/specification, use the relevant Postman API/spec
workflow instead. If the requested API, workspace, or target collection cannot
be identified from context and existing Postman data, ask a focused question
before making changes.

## Workflow

1. **Inspect the API project.** Identify the correct repository, read its local
   instructions, and inspect the relevant routes/controllers, DTOs or schemas,
   auth guards, response wrappers, and existing API documentation. Record the
   confirmed method, path, parameters, body, auth requirements, status codes,
   and response shape for each endpoint in scope.
2. **Read Postman MCP instructions.** Before using Postman tools, read the full
   `postman://instructions` resource. Discover the exact tools and schemas
   available in the current session; do not guess tool names or arguments.
3. **Inspect the destination.** Locate the requested workspace and collection.
   If an appropriate collection already exists, extend it instead of creating
   a duplicate. Preserve unrelated requests, variables, scripts, examples,
   descriptions, and collection settings.
4. **Plan organization and names.** Use a product/API-level collection name,
   not a name limited to one endpoint group. Group requests under folders named
   for API areas or resources (for example, `Auth`). Name each request with the
   final route segment only (for example, `login`, `refresh`, `create`, or
   `token-info`). If identical final segments would be ambiguous in the same
   folder, add the shortest useful qualifier. Keep the full HTTP method and
   route evident in the request URL.
5. **Define or update requests.** Match the source contract exactly:
   - Set method, full URL, path/query parameters, headers, body, and auth.
   - Use collection/environment variables for base URLs and configurable
     credentials. Never populate a real secret into a shared collection.
   - Account for **every property** in each request DTO/schema, including
     optional properties. Include them in the illustrative request body by
     default, using the DTO's documented example or a safe value. If a property
     is intentionally omitted from the body example, explicitly explain that
     omission and how to supply it.
   - Keep request bodies valid and aligned with DTO/schema types, validation,
     defaults, and constraints. Use example placeholders or safe dummy values
     only.
   - Avoid adding scripts unless useful and supported by the API contract.
     Scripts must not trigger external side effects or expose secrets.
6. **Document each request.** Add a concise Postman description that covers:
   - what the endpoint does;
   - every request DTO/schema property, with its type, required/optional
     status, description, example, default, and validation constraints when
     specified by the source;
   - required authorization and relevant headers;
   - every response DTO/schema property, with its type and documented meaning;
   - confirmed success status and response data shape; and
   - important documented error statuses and their meaning.

   Reconcile descriptions and saved JSON examples against the complete request
   and response DTO/schema property lists. Do not omit optional fields merely
   because they are optional. Describe the API's actual response envelope when
   present. Do not invent fields, error codes, or status codes. If the source
   is unclear or incomplete, state the uncertainty rather than presenting a
   guess as fact.
7. **Add saved response examples.** When response contracts are available,
   attach clearly named success examples with representative JSON and status
   codes. Add error examples when useful and supported by the source. Mark
   examples as illustrative; use obviously fake tokens, secrets, identifiers,
   and personal data. Include every response DTO/schema property in the
   example. Never save a real response containing credentials or sensitive
   data. A saved example is documentation, not a live test.
8. **Verify the saved collection.** Read it back from Postman and confirm
   collection/folder placement, request names, methods, full URLs, auth, bodies,
   descriptions, and examples. Verify each in-scope route appears exactly once
   unless the user requested variants. If a Postman write reports success but
   a field is missing or malformed on readback, repair it using the available
   exact tool and verify again.
9. **Report scope and limitations.** Summarize what changed and what was
   verified. State explicitly if requests were not executed (the default), and
   note any missing source contract details or intentionally excluded
   operations.

## Documentation conventions

- Keep collection names broad enough to grow as API areas are added; folders
  carry the endpoint grouping.
- Use short, predictable request names based on the final route segment.
- Prefer concise Markdown headings and bullets over copying entire source
  comments into Postman.
- Treat DTO/schema property coverage as a completeness requirement, not an
  optional summary: enumerate every input and output property and reconcile
  request bodies and saved response examples against that inventory.
- Separate confirmed behavior from examples and assumptions.
- Keep examples structurally realistic but unmistakably non-production.
- Do not claim the API was tested merely because the collection or saved
  examples were verified.
