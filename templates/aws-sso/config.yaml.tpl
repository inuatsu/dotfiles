# Rendered by scripts/03_render_templates.sh with `op inject`. Do not edit ~/.config/aws-sso/config.yaml directly.
SSOConfig:
    Default:
        SSORegion: ap-northeast-1
        StartUrl: {{ op://Employee/aws-sso-config/start_url }}
        DefaultRegion: ap-northeast-1
ConsoleDuration: 720
CacheRefresh: 168
UrlAction: open
LogLevel: error
HistoryLimit: 10
HistoryMinutes: 1440
ProfileFormat: "{{ "{{ FirstItem .AccountName (nospace .AccountAlias) }}" }}:{{ "{{ .RoleName }}" }}"
FullTextSearch: true
SecureStore: 1password
OnePassword:
    Vault: aws-sso
    AuthType: desktop
    Account: {{ op://Employee/aws-sso-config/account }}
