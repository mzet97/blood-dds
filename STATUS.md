# STATUS

Estado do BloodDDS em 2026-12-29 à noite (horário de Brasília). Este arquivo é o primeiro a ser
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

## M2 em andamento (atualizado em 2026-12-29, 22h40)

- **Laboratório pronto e com controle verde.** `~/blooddds-lab/cyclonedds-rust` está no commit
  fixado `e3d368df1b1f…` (submódulo `vendor/cyclonedds` `5131ff35`, 0.5.1-2902 — mas a
  biblioteca que os exemplos ligam é a do crate `cyclonedds-src` 1.0.3, `libddsc.so.11`, que se
  anuncia como 0.11.0.1). Precisa de `LD_LIBRARY_PATH` (exportado em `~/blooddds-lab/env.sh`).
- **Caso A (Rust→Rust) PASS** com `<NetworkInterface address="10.255.255.254"/>`: publicador
  exit 0, assinante exit 0, `OK: received all 10 samples` (`docs/evidence/m2-case-a.log`).
- **Falha reproduzida e explicada (ENV-20)**: com a interface `127.0.0.1` o mesmo caso dá
  `TIMEOUT`. Neste WSL2 em modo espelhado o kernel roteia `127.0.0.1` pela `loopback0` (índice
  3, MTU 1500 — é também a causa do teto de 1472 octetos), e o CycloneDDS descarta em silêncio
  todo SPDP que chega por uma interface que ele não habilitou
  (`accept_packet_from_interface` → `FIIIR_NO_MATCH` em `ddsi_discovery_spdp.c`). `10.255.255.254`
  é endereço da própria `lo` e é entregue nela. Registra para o BloodDDS: no mesmo host,
  anunciar e endereçar pares CycloneDDS por `10.255.255.254`, nunca por `127.0.0.1`.
- **Caso D — captura independente BLOCKED (ENV-21)**: `tshark -i lo` responde `You do not have
  permission to capture on device "lo"`; o usuário `zet` não está no grupo `wireshark` e o agente
  não tem `sudo`. Comando do dono, uma vez dentro do WSL, respondendo "Yes":
  `sudo usermod -aG wireshark zet && sudo dpkg-reconfigure wireshark-common`, depois
  `wsl --shutdown` no Windows para o grupo valer. Até lá, D será registrado como "exit 0 e
  validado pelo destinatário", nunca como "visto no fio".
- Scripts de evidência do M2: `docs/evidence/run-m2.sh` (`gate`, `lab`, `case-a`; a matriz entra
  nele).
- **Confiabilidade no `blood_rtps` 0.2.0 pronta e commitada (`a7b4ecd`, ainda sem tag — a tag
  v0.2.0 sai no fechamento do M2).** Camada `state.blood` como transições puras: `ReliableWriter`
  (histórico limitado, estado por leitor, `write`, `on_timer`, `on_acknack`, `entry`) e
  `ReliableReader` (entrega em ordem acima de lacuna, `on_data`, `on_heartbeat`, `on_gap`,
  `take`), com `Action` e `action_submessage`. 36 testes no pacote (12 novos), incluindo o
  REL-01, `GAP` de várias mensagens, leitor tardio, janela de 256, os dois pares dirigidos por
  datagramas codificados nas duas ordens de byte e um semeado com perdas aleatórias (64
  sementes). Portão dos quatro pacotes em `docs/evidence/m2-gate.log`. O `package.lock` do
  BloodDDS aponta para o commit novo.
- Fatos da linguagem aprendidos no M2 em `docs/environment.md` (chamada de método, `mut` no
  call site, `move` para tirar um campo, vistas de elemento, limite de ~10 KB por escrita).

## O que foi implementado

- `blood_cdr` 0.1.0 (commit `cfa1057`): XCDR1, vetor § 5.1 LE e BE byte a byte, recusas
  antes de ler/alocar, varredura de truncamento, round trip semeado.
- `blood_rtps` 0.1.0 (commit `8b5f880`): tipos de fio, cabeçalho, todas as submensagens do
  protocolo, listas de parâmetros, portas padrão; decodificador que nunca lê além da
  submensagem nem entra em loop; vetor § 5.2 e as 64 truncações.
- `blood_udp` 0.1.0 (commit `f2a3fb2`): recebimento classificado, drenagem com offsets,
  reator de sockets e temporizadores sobre um `Poll`; seis testes em sockets reais, um deles
  semeado; probes compilados, incluindo `probe_mtu`.
- `blood_dds`: `incoming` (amostras de um datagrama) e `data_datagram` (um DATA para todos os
  leitores); oito testes; exemplos `explicit_pub`/`explicit_sub` com dois tipos.
- Documentos: `README.md`, `docs/environment.md` (ENV-01…19 e os fatos da linguagem aprendidos
  no M1), `docs/architecture.md` (estado do M1 e decisões), `docs/conformance.md` (linhas do
  M1 em PASS com cláusula, teste e evidência), `docs/interop.md` (restrições medidas antes da
  primeira execução), `docs/evidence/` com `run-m1.sh`.

## Publicação

| Repositório | Tag | Commit | blood.so |
|---|---|---|---|
| https://github.com/mzet97/blood-cdr | v0.1.0 | `cfa1057` | "passed a source check" |
| https://github.com/mzet97/blood-rtps | v0.1.0 | `8b5f880` | "passed a source check" |
| https://github.com/mzet97/blood-udp | v0.1.0 | `f2a3fb2` | "passed a source check" |

A listagem no diretório depende do build do site (a cada 4 h; tópicos verificados a cada hora)
e ainda não foi conferida. `blood_dds` ainda não tem tag nem repositório remoto (tag `v0.1.0`
no M2). Consumo verificado do GitHub: `docs/evidence/m1-publish.log`.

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
  anuncia (ver `docs/interop.md`).
- **tshark sem permissão de captura** (ENV-21): Caso D fica sem a captura independente até o
  dono rodar o comando acima.
- Multicast entre hosts no WSL2 (modo espelhado): não verificado; vai para o M6.
- Segundo host (servidor): o dono informa IP e SO quando o M6 começar.

## Testes restantes

Nenhum bloqueia o avanço do M1. A partir do M2, cada linha de `docs/conformance.md` (DISC,
REL, API, QOS, SIM, MODEL, INTEROP) vira teste.

## Próximo comando útil

Simulador no `blood_udp`: transporte em memória (`Transport .Memory`) com perda, duplicação,
atraso, reordenação e saturação sobre relógio virtual, por TDD em
`cd /mnt/d/TI/git/blood-udp && blood test`. Depois dele: SPDP por unicast no `blood_dds` (para
`10.255.255.254:16650` e os locators que o CycloneDDS anuncia), SEDP confiável, API tipada,
`interop_pub/sub` e a matriz (B, C, D ×3) em `bash docs/evidence/run-m2.sh`.
