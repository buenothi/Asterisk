[general]
static=yes
writeprotect=yes

; Chamadas que chegam da operadora (DID). Por enquanto: desliga.
; No futuro dá para tocar os ramais aqui: Dial(PJSIP/1001&PJSIP/1002,30)
[from-trunk]
exten => _X.,1,Hangup()
exten => s,1,Hangup()

; Modo ramal: chamadas que a central (FreePBX/3CX) manda para este ramal.
; Só teste de eco: disque o ramal do Asterisk (ex. 2099) de um ramal da
; central e ouça a própria voz. Nada aqui disca para fora.
[from-pbx]
exten => _X.,1,Answer()
 same => n,Playback(beep)
 same => n,Echo()
exten => s,1,Goto(from-pbx,600,1)

; O que um softphone pode discar: SÓ outros ramais e o teste de eco (600).
; Não há rota para a operadora aqui de propósito: se a senha de um ramal
; vazar, ninguém consegue fazer ligações pagas por ele.
[from-agents]
exten => 600,1,Answer()
 same => n,Playback(beep)
 same => n,Echo()
exten => _X.,1,Dial(PJSIP/${EXTEN},30)
 same => n,Hangup()

; "Me ligue": o n8n liga primeiro para o atendente; quando ele atende,
; cai aqui com EXTEN = número do cliente (DDD + número).
; MODE=operadora: disca pela operadora. MODE=ramal: disca pela central
; (TRUNK_NAME=pbx), que aplica a rota de saída e a bina dela.
[discador]
exten => _X.,1,NoOp(Me ligue: chamando cliente ${EXTEN})
 same => n,Set(CALLERID(all)=${TRUNK_CALLERID_NAME} <${TRUNK_CALLERID}>)
 same => n,Playback(beep)
 same => n,Dial(PJSIP/${DIAL_PREFIX}${EXTEN}@${TRUNK_NAME},${DIAL_TIMEOUT})
 same => n,NoOp(Resultado: ${DIALSTATUS})
 same => n,GotoIf($["${DIALSTATUS}" = "ANSWER"]?fim)
 same => n,Playback(beep)
 same => n,Playback(beep)
 same => n(fim),Hangup()
