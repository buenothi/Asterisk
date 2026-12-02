# "Me ligue" com Asterisk (modo ramal ou modo operadora)

O mesmo template serve para qualquer cliente. Escolha no `.env`:

| `MODE` | Quem tem a linha externa | Onde ficam os atendentes | Quando usar |
|---|---|---|---|
| `ramal` | a central (FreePBX, 3CX, PABX em nuvem da operadora) | ramais da central | **Padrão.** Já existe central (a da Performa ou a do cliente) |
| `operadora` | o próprio Asterisk (tronco SIP direto) | softphones registrados no Asterisk (`AGENTS`) | cliente sem central nenhuma |

Imagem nova: `performa/asterisk-discador:2.1` (rode `docker compose build`). O modo `operadora` continua igual ao 2.0.

## Modo ramal (FreePBX)

```
Cliente no WhatsApp: "me liga?" → tool solicitar_ligacao (n8n)
1. n8n ──ARI──► Asterisk (ramal 2099 do FreePBX)
2. Asterisk ──► FreePBX ──► ramal do atendente (2001) toca
3. Atendente atende → bip
4. Asterisk ──► FreePBX ──rota de saída/tronco da operadora──► celular do cliente
5. Cliente atende → as duas pontas se falam
```

Testado aqui com dois Asterisk 20.6 (um fazendo papel de FreePBX): o ramal registra (`Registered`), a ARI vê a central `online`, o POST da ARI fez a central receber a chamada para o atendente 2001 e, depois, para o número do cliente, as duas autenticadas como ramal 2099. Ligar para o 2099 a partir da central cai no eco. Falta o teste no seu FreePBX de verdade.

### 1. No FreePBX

1. **Applications → Extensions → Add Extension → Add New SIP [chan_pjsip] Extension**
   - User Extension: `2099` · Display Name: `Me ligue` (é o que aparece no telefone do atendente)
   - Outbound CID: o seu número (DID), no formato que o tronco pede (é a bina que o cliente vê)
   - Secret: uma senha forte (vai em `PBX_PASSWORD`)
   - Submit e **Apply Config** (botão vermelho).
2. **Connectivity → Outbound Routes**: confira que existe rota para o tronco da operadora cujo *Dial Pattern* aceita o número como o n8n manda (DDD + número, 10 ou 11 dígitos). Se a rota pedir prefixo (ex. `0`), use `DIAL_PREFIX=0` no `.env`. Se a rota tiver *Route Password* ou restrição por ramal, libere o 2099.
3. **Connectivity → Firewall → Networks**: adicione o IP do Mac como **Trusted**. Sem isso o firewall/fail2ban do FreePBX pode bloquear o Asterisk depois de alguma falha de senha.
4. Porta SIP do PJSIP: **Settings → Asterisk SIP Settings → SIP Settings [chan_pjsip]** (normalmente 5060). Vai em `PBX_PORT`.
5. A VM do FreePBX precisa de IP próprio na rede (placa de rede em modo **bridge**), para o Mac e a VM se enxergarem.

### 2. No `.env` do Asterisk

```
MODE=ramal
ARI_PASSWORD=...
SIP_PUBLIC_ADDRESS=192.168.15.20   # IP do Mac na rede (reserve no DHCP do roteador)
SIP_PORT=5080
PBX_HOST=192.168.15.30             # IP da VM do FreePBX
PBX_EXT=2099
PBX_PASSWORD=...                   # o Secret do passo 1
```

Sem `COMPOSE_PROFILES=ddns`, o DuckDNS não sobe (não precisa neste modo). Para 3CX: `PBX_EXT` = ramal, `PBX_AUTH_USER` = "ID de autenticação" do 3CX.

```
docker compose build && docker compose up -d
docker logs asterisk | head        # "Configs geradas (modo ramal): ramal 2099 na central ..."
docker exec asterisk asterisk -rx "pjsip show registrations"   # pbx-reg ... Registered
```

**Teste de áudio:** de um ramal do FreePBX, disque `2099`. Você ouve um bip e a própria voz (eco).

**Roteador:** neste modo o Mac não precisa receber SIP da internet. O NAT da 5080 e da 10000-10050 para o Mac pode ser removido; quem precisa falar com a operadora agora é a VM do FreePBX.

### 3. No n8n (sub-workflow `solicitar_ligacao`)

Credencial igual: **Basic Auth**, usuário `n8n`, senha = `ARI_PASSWORD`.

**1) A central está acessível?** GET `http://asterisk:8088/ari/endpoints/PJSIP/pbx` → `"state":"online"`. Se `offline`, a tool responde "atendente indisponível agora". (Aqui não dá para ver se o *atendente* está logado no FreePBX; se ninguém atender em `timeout` segundos, nada acontece.)

**2) Disparar:** POST `http://asterisk:8088/ari/channels` com os query parameters:
- `endpoint` = `PJSIP/2001@pbx` (ramal do atendente no FreePBX; pode ser um **grupo de toque** ou **fila** do FreePBX, aí tocam vários)
- `context` = `discador`
- `extension` = número do cliente, DDD + número (`{{ $json.number.replace(/\D/g,'').replace(/^55/,'') }}`)
- `priority` = `1`
- `timeout` = `30`

O FreePBX troca a identificação: o telefone do atendente mostra "Me ligue" (nome do ramal 2099), não o número do cliente. O número ele vê na conversa do Chatwoot.

---

# Modo operadora (Asterisk sozinho, sem central)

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
2. **DNS**: `sip.performacloud.com.br` CNAME → `sip-performa.duckdns.org`, **DNS only (nuvem cinza)**. O serviço `duckdns` desta stack mantém o `sip-performa` com o IP público atual. O túnel do Cloudflare **não** leva UDP.
3. **Roteador (NAT)**: UDP `5060` (ou o `SIP_PORT` escolhido) e UDP `10000-10050` para o IP do Mac.
4. **Softphone** do atendente (Zoiper, Linphone, MicroSIP): servidor `sip.performacloud.com.br:5060`, usuário `1001`, senha do `AGENTS`, transporte UDP. Teste discando **600** (eco: você ouve a própria voz = áudio ok nos dois sentidos).

## Subir

```
cp .env.example .env    # MODE=operadora, COMPOSE_PROFILES=ddns e o bloco da operadora
docker compose build    # gera performa/asterisk-discador:2.1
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

- **Roteador Vivo de fibra**: ele não repassa a UDP 5060 (reservada à linha fixa dele). Use `SIP_PORT=5080` e o NAT 5080→5080; no softphone, `sip.performacloud.com.br:5080`.

- **Operadora não registra**: confira usuário/servidor e se ela exige registro; `docker exec asterisk asterisk -rx "pjsip set logger on"` mostra o SIP no log.
- **Áudio mudo num sentido**: quase sempre NAT/RTP. Confira o NAT 10000-10050/udp e se `sip.performacloud.com.br` resolve para o IP público atual. Teste o softphone no 4G (fora da sua rede); se no 4G funciona e no Wi-Fi de casa não, o roteador não faz "hairpin NAT".
- **IP mudou**: o vigia (`IP_WATCH_INTERVAL`) reinicia o Asterisk sozinho quando não houver chamada.
