; ===== Transporte: por onde o Asterisk fala SIP =====
; SIP_PUBLIC_ADDRESS pode ser IP ou nome (ex.: sip.performacloud.com.br).
; No modo ramal com a central na mesma rede: IP do host Docker na LAN.
; O nome é resolvido quando o Asterisk inicia; o entrypoint reinicia o
; Asterisk sozinho se o IP público mudar (IP_WATCH_INTERVAL).
[transport-udp]
type=transport
protocol=udp
bind=0.0.0.0:${SIP_PORT}
external_media_address=${SIP_PUBLIC_ADDRESS}
external_signaling_address=${SIP_PUBLIC_ADDRESS}
${LOCAL_NET_LINES}

; ===== Tronco: operadora SIP (MODE=operadora) ou central/PBX (MODE=ramal) =====
; No modo ramal, TRUNK_NAME=pbx e TRUNK_USER é o número do ramal na central.
[${TRUNK_NAME}-auth]
type=auth
auth_type=userpass
username=${TRUNK_AUTH_USER}
password=${TRUNK_PASSWORD}

[${TRUNK_NAME}]
type=aor
contact=sip:${TRUNK_HOST}:${TRUNK_PORT}
qualify_frequency=60

[${TRUNK_NAME}]
type=endpoint
transport=transport-udp
context=${TRUNK_CONTEXT}
disallow=all
allow=${CODECS}
outbound_auth=${TRUNK_NAME}-auth
aors=${TRUNK_NAME}
from_user=${TRUNK_USER}
from_domain=${TRUNK_HOST}
direct_media=no
rtp_symmetric=yes
force_rport=yes
rewrite_contact=yes
send_pai=yes
dtmf_mode=rfc4733

[${TRUNK_NAME}-identify]
type=identify
endpoint=${TRUNK_NAME}
match=${TRUNK_HOST}

; ===== Modelo dos ramais dos atendentes (softphones) =====
; Os blocos de cada ramal são gerados pelo entrypoint a partir de AGENTS.
[agente-modelo](!)
type=endpoint
transport=transport-udp
context=from-agents
disallow=all
allow=${CODECS}
direct_media=no
rtp_symmetric=yes
force_rport=yes
rewrite_contact=yes
dtmf_mode=rfc4733

[agente-aor-modelo](!)
type=aor
max_contacts=1
remove_existing=yes
qualify_frequency=30
