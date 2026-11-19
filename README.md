# "Me ligue" só com Asterisk (sem 3CX)

## Como a ligação acontece

```
Cliente no WhatsApp: "me liga?" → agente confirma o número → tool solicitar_ligacao (n8n)
1. n8n ──ARI (rede interna, http://asterisk:8088)──► Asterisk
2. Asterisk ──SIP──► softphone do atendente (ramal 1001) toca, mostrando "Me ligue <número>"
3. Atendente atende → bip
4. Asterisk ──SIP──► operadora ──► celular do cliente (aparece o seu DID)
5. Cliente atende → Asterisk une as duas pontas
```

Paga-se só o minuto da perna 4. A perna 2 é interna (softphone registrado no Asterisk).

## O que mudou em relação ao asterisk-docker (3CX)

| Arquivo | Antes (3CX) | Agora |
|---|---|---|
| `templates/pjsip.conf.tpl` | Asterisk registrava como ramal no 3CX | Tronco da **operadora** + **modelo** de ramal para softphones |
| `entrypoint.sh` | só `envsubst` | também gera o registro na operadora e um bloco por ramal a partir de `AGENTS`; vigia o IP dinâmico |
| `templates/extensions.conf.tpl` | `Dial(PJSIP/num@3cx)` | `Dial(PJSIP/num@operadora)` com o seu DID como bina; contexto `from-agents` sem saída para a operadora (anti-fraude) |
| `templates/modules.conf.tpl` | não existia | desliga o `chan_sip` antigo, que disputa a porta 5060 com o PJSIP |
| `docker-compose.yaml` / `.env.example` | variáveis do 3CX | variáveis da operadora e dos ramais; imagem `2.0` |
| `Dockerfile`, `ari`, `http`, `rtp` | | iguais |

Testado aqui (Asterisk 20.6, mesmo do Ubuntu 24.04): configs geradas, PJSIP sobe na 5060, ARI responde, ramal aparece `offline` antes de registrar, e o container para com erro se faltar variável ou a senha do ramal for curta.

## Onde colocar

Stack própria em `Docker - Stacks/Asterisk/`, como o Chatwoot e o CloudFlareTunnel:

```
Docker - Stacks/Asterisk/
├── docker-compose.yaml
├── Dockerfile
├── entrypoint.sh
├── .env              (cópia preenchida do .env.example)
├── .env.example
├── README.md
└── templates/  (ari, extensions, http, modules, pjsip, rtp .conf.tpl)
```

Os arquivos antigos dessa pasta (`compose-trecho.yaml`, `guia-asterisk-discador.md`, `pjsip.conf`) são da época do 3CX: mova para `Asterisk/_antigo/` ou apague. A pasta `N8N/asterisk-docker` (versão 3CX) pode ficar como referência; não suba as duas juntas, porque ambas usam o nome `asterisk` e a porta 5060. Se a versão 3CX estiver rodando, derrube antes: `docker rm -f asterisk`.

A stack `docker-n8n` precisa estar no ar antes, porque a rede `docker-n8n_private-bridge` é criada por ela. No Portainer: Stacks → Add stack → Upload/Web editor com este compose (o `build: .` exige subir pela pasta no terminal; pelo Portainer, gere a imagem antes com `docker compose build`).

## Pré-requisitos fora do Docker

1. **Operadora SIP** brasileira com conta SIP (servidor, usuário, senha), **DID** e pré-pago. Anote se ela pede registro (`TRUNK_REGISTER=yes`) e em que formato quer o número discado (só DDD+número, ou com `0`/código de operadora → `DIAL_PREFIX`).
2. **DNS**: `sip.performacloud.com.br` tipo A, **DNS only (nuvem cinza)**, apontando para o seu IP público. Como o IP é dinâmico, rode um atualizador de DDNS da Cloudflare (ex.: container `favonia/cloudflare-ddns` com um token de API só de "Edit DNS" da zona). O túnel do Cloudflare **não** leva UDP.
3. **Roteador (NAT)**: UDP `5060` (ou o `SIP_PORT` escolhido) e UDP `10000-10050` para o IP do Mac.
4. **Softphone** do atendente (Zoiper, Linphone, MicroSIP): servidor `sip.performacloud.com.br:5060`, usuário `1001`, senha do `AGENTS`, transporte UDP. Teste discando **600** (eco: você ouve a própria voz = áudio ok nos dois sentidos).

## Subir

```
cp .env.example .env    # preencha
docker compose build    # gera performa/asterisk-discador:2.0
docker compose up -d
docker logs asterisk | head      # "Configs geradas: tronco ..., 1 ramal(is) ..."
docker exec asterisk asterisk -rx "pjsip show registrations"   # operadora: Registered
docker exec asterisk asterisk -rx "pjsip show contacts"        # 1001 aparece quando o softphone logar
```

## A tool no n8n (dois HTTP Request no sub-workflow `solicitar_ligacao`)

Credencial: **Basic Auth**, usuário `n8n`, senha = `ARI_PASSWORD`.

**1) Atendente está online?**
- GET `http://asterisk:8088/ari/endpoints/PJSIP/1001`
- Resposta `{"state":"online"}` ou `"offline"`. Se offline, a tool devolve ao agente "atendente indisponível agora" (ele oferece agendar ou passa para o Chatwoot). Sem esse teste, o passo 2 volta erro `Allocation failed`.

**2) Disparar a ligação**
- POST `http://asterisk:8088/ari/channels`
- Query parameters:
  - `endpoint` = `PJSIP/1001`
  - `context` = `discador`
  - `extension` = número do cliente só com DDD + número (ex. `11999998888`; tire o `55` que vem do WhatsApp)
  - `priority` = `1`
  - `callerId` = `Me ligue <11999998888>` (é o que aparece no softphone do atendente)
  - `timeout` = `30` (segundos tocando no atendente)
- Resposta 200 com o `id` do canal = ligação iniciada.

Normalização do número num Code/Set antes do POST:
`{{ $json.number.replace(/\D/g,'').replace(/^55/,'') }}`

Vários atendentes: troque `PJSIP/1001` pelo primeiro ramal que estiver `online` (GET `http://asterisk:8088/ari/endpoints` lista todos).

Atendente sem softphone: `endpoint` = `PJSIP/<celular do atendente>@operadora` também funciona (a operadora liga para o celular dele primeiro). Paga as duas pernas, mas não precisa de softphone.

## Segurança (a 5060 fica aberta para a internet)

- Robôs varrem a 5060 o dia todo. Senha de ramal com 12+ caracteres é exigida pelo entrypoint; use `openssl rand -base64 18`. Trocar `SIP_PORT` para algo como `5080` (e o NAT igual) corta quase todo o ruído.
- Ramais **não conseguem** ligar para fora (`from-agents` só disca ramal e 600). Senha vazada não vira conta telefônica.
- Na operadora: pré-pago ou limite de crédito baixo, e bloqueio de internacional.
- A ARI (8088) não é publicada; só containers da rede `docker-n8n_private-bridge` alcançam.

## Se der problema

- **Operadora não registra**: confira usuário/servidor e se ela exige registro; `docker exec asterisk asterisk -rx "pjsip set logger on"` mostra o SIP no log.
- **Áudio mudo num sentido**: quase sempre NAT/RTP. Confira o NAT 10000-10050/udp e se `sip.performacloud.com.br` resolve para o IP público atual. Teste o softphone no 4G (fora da sua rede); se no 4G funciona e no Wi-Fi de casa não, o roteador não faz "hairpin NAT".
- **IP mudou**: o vigia (`IP_WATCH_INTERVAL`) reinicia o Asterisk sozinho quando não houver chamada.
