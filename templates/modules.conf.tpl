[modules]
autoload=yes
; chan_sip (antigo) disputa a porta 5060 com o PJSIP: desligado.
noload => chan_sip.so
; Módulos que só geram erro no log e não são usados aqui.
noload => res_config_ldap.so
noload => res_geolocation.so
noload => res_phoneprov.so
noload => cel_pgsql.so
noload => cel_tds.so
noload => cdr_pgsql.so
noload => cdr_tds.so
noload => res_hep.so
noload => res_hep_pjsip.so
noload => res_hep_rtcp.so
