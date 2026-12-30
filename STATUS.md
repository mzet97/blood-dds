# STATUS

Estado do BloodDDS em 2026-12-30 de madrugada (horário de Brasília). Este arquivo é o primeiro a ser
lido ao retomar: ele diz o que está verificado, o que mudou, o que falhou de forma reproduzível,
o que falta testar e qual é o próximo comando útil.

## Último marco verificado

**M1 — CDR, camada de fio RTPS e UDP com destinos explícitos.** Portão de comando completo e
verde nos quatro pacotes: `blood check` ok, `blood lint` 0 achados, `blood test` em dev,
`--seeds 0:64`, `--engine native` e `--release` (`blood_cdr` 17 testes, `blood_rtps` 24,
`blood_udp` 6, `blood_dds` 8). Dois processos novos trocam amostras por UDP em loopback com
"RTPS com destinos explícitos" — três execuções, exit 0 nos dois, stderr vazio — e os caminhos
negativos saem com o código documentado. Auditoria AUDIT-01/02 limpa: 45 arquivos `.blood` nos
cinco repositórios sem nenhum padrão proibido, binários só com `libc.so.6`. As três
bibliotecas estão **publicadas** no GitHub (`mzet97/blood-cdr`, `blood-rtps`, `blood-udp`,
tag `v0.1.0`, MIT, tópico `blood-so`), um consumidor limpo as adiciona a partir do GitHub e
roda, e as três submissões em blood.so/submit responderam "passed a source check".
Critério de avanço atendido. Evidências: `docs/evidence/m1-*.log`.

## M2 em andamento (atualizado em 2026-12-30, 01h30)

- **Laboratório pronto e com controle verde.** `~/blooddds-lab/cyclonedds-rust` está no commit
  fixado `e3d368df1b1f…` (submódulo `vendor/cyclonedds` `5131ff35`, 0.5.1-2902 — mas a
  biblioteca que os exemplos ligam é a do crate `cyclonedds-src` 1.0.3, `libddsc.so.11`, que se
  anuncia como 0.11.0.1). Precisa de `LD_LIBRARY_PATH` (exportado em `~/blooddds-lab/env.sh`).
- **Caso A (Rust→Rust) PASS** com `<NetworkInterface address="10.255.255.254"/>`: publicador
  exit 0, assinante exit 0, `OK: received all 10 samples` (`docs/evidence/m2-case-a.log`).
- **Falha reproduzida e explicada (ENV-20)**: com a interface `127.0.0.1` o mesmo caso dá
  `TIMEOUT`. Neste WSL2 em modo espelhado o kernel roteia `127.0.0.1` pela `loopback0` (índice
  3, MTU 1500 — é também a causa do teto de 1472 octetos), e o CycloneDDS descarta em silêncio
  todo SPDP que chega por uma interface que ele não habilitou. `10.255.255.254` é endereço da
  própria `lo` e é entregue nela. Regra para o BloodDDS: no mesmo host, anunciar e endereçar
  pares CycloneDDS por `10.255.255.254`, nunca por `127.0.0.1`.
- **Caso D — captura independente BLOCKED (ENV-21)**: `tshark -i lo` responde `You do not have
  permission to capture on device "lo"`; o usuário `zet` não está no grupo `wireshark` e o agente
  não tem `sudo`. Comando do dono, uma vez dentro do WSL, respondendo "Yes":
  `sudo usermod -aG wireshark zet && sudo dpkg-reconfigure wireshark-common`, depois
  `wsl --shutdown` no Windows para o grupo valer. Até lá, D será registrado como "exit 0 e
  validado pelo destinatário", nunca como "visto no fio".
- **Confiabilidade no `blood_rtps` 0.2.0 pronta e commitada (`b40d3c6`, ainda sem tag — a tag
  v0.2.0 sai no fechamento do M2).** `state.blood` como transições puras: `ReliableWriter`
  (histórico limitado, estado por leitor, `write`/`write_change`, `on_timer`, `on_acknack`,
  `entry`, `reader_starts_from` para leitor tardio de writer VOLATILE) e `ReliableReader`
  (entrega em ordem acima de lacuna, `on_data`/`on_change`, `on_heartbeat`, `on_gap`, `take`);
  `Sample.kind` leva o tipo de mudança (vivo/dispose/unregister, `STATUS_INFO` no DATA). 40
  testes nos quatro modos e `--seeds 0:64`.
- **Simulador no `blood_udp` 0.2.0 pronto e commitado (`2d2a6fd`)**: `Network` com endpoints,
  caixas com capacidade, fio com prazo e plano de falhas (perda, duplicação, atraso, retenção,
  corte de enlace); 14 testes nos quatro modos.
- **Núcleo do `blood_dds` pronto como transições puras (26 testes, `blood check`/`lint`/quatro
  modos verdes, ainda sem commit).** `qos.blood`, `plist.blood`, `discovery.blood` (vetores
  SPDP de 76 e SEDP de 112 octetos escritos à mão), e o participante: `Participant.new`,
  `add_writer`/`add_reader`/`remove_endpoint`, `write`, `read`/`take`, `matched`, `on_timer`,
  `on_datagram`. SPDP por unicast com resposta e lease; SEDP sobre a camada de confiabilidade
  (histórico inteiro para quem chega tarde, reparo por HEARTBEAT/ACKNACK, retirada por
  STATUS_INFO); casamento por tópico, tipo e QoS; dados de usuário confiáveis ou best-effort
  com profundidade KEEP_LAST. Doze testes no simulador cobrem DISC-01, DISC-02, SIM-01, MODEL-01
  e a parte unitária de QOS-01 (ver `docs/conformance.md`). Três bugs reais achados pelos testes:
  writers SEDP sem proxy de leitor (ACKNACK ignorado), `readerId`/`writerId` trocados no
  tratamento do ACKNACK, e writer best-effort sem payload.
- Correção de citação: SPDP é RTPS 2.5 § 8.5.3 e SEDP § 8.5.4 (§§ 10.3/10.4 são de payload
  serializado); conformance, arquitetura e cabeçalhos corrigidos.
- Fatos da linguagem aprendidos no M2 em `docs/environment.md` (chamada de método, `mut` no
  call site, `move` para tirar um campo, vistas de elemento, `std.mem.take`, limite de ~10 KB
  por escrita, o lock `.Git` só vê o que está commitado).

## O que foi implementado

- `blood_cdr` 0.1.0 (commit `cfa1057`): XCDR1, vetor § 5.1 LE e BE byte a byte, recusas
  antes de ler/alocar, varredura de truncamento, round trip semeado.
- `blood_rtps` 0.2.0 (commits `a7b4ecd`…`b40d3c6`): tipos de fio, cabeçalho, todas as
  submensagens do protocolo, listas de parâmetros, portas padrão; decodificador que nunca lê
  além da submensagem nem entra em loop; vetor § 5.2 e as 64 truncações; confiabilidade como
  transições puras.
- `blood_udp` 0.2.0 (commit `2d2a6fd`): recebimento classificado, drenagem com offsets,
  reator de sockets e temporizadores sobre um `Poll`; simulador de rede com falhas programáveis.
- `blood_dds`: M1 — `incoming` e `data_datagram`, exemplos `explicit_pub`/`explicit_sub`;
  M2 — QoS, listas de parâmetros, dados de descoberta e o participante puro (ver acima).
- Documentos: `README.md`, `docs/environment.md` (ENV-01…21 e os fatos da linguagem),
  `docs/architecture.md` (estado e decisões do M2), `docs/conformance.md` (DISC-01/02, REL-01,
  SIM-01, MODEL-01, QOS-01 em PASS no simulador/unidade; INTEROP-A PASS; o resto NOT RUN/BLOCKED),
  `docs/interop.md`, `docs/evidence/` com `run-m1.sh` e `run-m2.sh`.

## Publicação

| Repositório | Tag | Commit | blood.so |
|---|---|---|---|
| https://github.com/mzet97/blood-cdr | v0.1.0 | `cfa1057` | "passed a source check" |
| https://github.com/mzet97/blood-rtps | v0.1.0 | `8b5f880` | "passed a source check" |
| https://github.com/mzet97/blood-udp | v0.1.0 | `f2a3fb2` | "passed a source check" |

A listagem no diretório depende do build do site (a cada 4 h; tópicos verificados a cada hora)
e ainda não foi conferida. `blood_dds` ainda não tem tag nem repositório remoto (tag `v0.1.0`
no M2); as tags v0.2.0 de `blood-rtps` e `blood-udp` saem no fechamento do M2. Consumo
verificado do GitHub: `docs/evidence/m1-publish.log`.

## Falhas reproduzíveis

Nenhuma pendente. Durante o M1, o primeiro teste semeado do `blood_udp` falhou por um fato da
plataforma, não do código: datagrama acima de **1472 octetos não cruza o loopback** deste WSL2
(MTU 1500, sem fragmentação) e some em silêncio; medido com probe em Blood e com socket puro,
registrado como ENV-17 e limitação conhecida. A ordem global entre dois sockets também não é
preservada (ENV-18); os testes e o assinante verificam sequência **por writer**.

## Pendências conhecidas

- **VendorId**: o fio anuncia `VENDORID_UNKNOWN {0,0}`; solicitar identificação de fornecedor à
  OMG é ação do dono. Até lá, a constante fica isolada em `blood_rtps.VENDORID_UNKNOWN`.
- **Listagem no blood.so**: conferir `https://blood.so/packages/` após o próximo build do site.
- **Mesmo host**: sem `SO_REUSEADDR` no std, Blood e CycloneDDS não dividem a porta multicast
  do SPDP; a descoberta do lado Blood nos casos C–F é por unicast aos locators que o par
  anuncia (ver `docs/interop.md`). Verificado no código do CycloneDDS fixado: ele responde a um
  SPDP não dirigido com um SPDP dirigido ao participante novo, 4 vezes em ~1 s — o Blood aprende
  o CycloneDDS só por unicast.
- **tshark sem permissão de captura** (ENV-21): Caso D fica sem a captura independente até o
  dono rodar o comando acima.
- **Limite conhecido do núcleo**: uma retirada (STATUS_INFO) aplicada antes de o anúncio que ela
  retira ser reparado não é rastreada — o anúncio, quando chega, é aplicado como vivo.
- Multicast entre hosts no WSL2 (modo espelhado): não verificado; vai para o M6.
- Segundo host (servidor): o dono informa IP e SO quando o M6 começar.

## Testes restantes

No M2: adaptador de execução (sockets, `Poll`, temporizadores), API tipada, `interop_pub/sub`,
matriz B–F em processos reais, auditoria AUDIT-01/02 do M2. Nenhuma linha de `docs/conformance.md`
está em FAIL.

## Próximo comando útil

Commitar o núcleo do `blood_dds` (26 testes verdes) e escrever `runtime.blood`, o adaptador
que liga o `Participant` puro a sockets reais (`needs { std.sys.Net, std.sys.Poll, std.sys.Clock }`:
bind nas portas de metatraffic e de usuário do índice escolhido, laço de `Poll` com
`on_timer(agora)`, `on_datagram` por datagrama recebido), por TDD em
`cd /mnt/d/TI/git/BloodDDS && blood test`. Depois: API tipada (`DomainParticipant`, `Topic<T>`,
`DataWriter<T>`, `DataReader<T>`, `read`/`take`, `wait_for_match`), `interop_pub/sub` e a matriz
(B, C, D ×3) em `bash docs/evidence/run-m2.sh`.
