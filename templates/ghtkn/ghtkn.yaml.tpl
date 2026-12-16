# Rendered by scripts/03_render_templates.sh with `op inject`. Do not edit ~/.config/ghtkn/ghtkn.yaml directly.
# yaml-language-server: $schema=https://raw.githubusercontent.com/suzuki-shunsuke/ghtkn/main/json-schema/ghtkn.json
backend:
  type: agent
apps:
  # The first app is the default for `ghtkn exec` (the gh wrapper) outside personal repositories.
  - name: {{ op://Employee/ghtkn-config/org_app_name }}
    client_id: {{ op://Employee/ghtkn-config/org_client_id }}
    git_owner: {{ op://Employee/ghtkn-config/org }}
  - name: inuatsu-ghtkn
    client_id: Iv23li1YyP3UH8o1akF2
    git_owner: inuatsu
