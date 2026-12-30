# STATUS

Estado do BloodDDS em 2026-12-30, 19h30 (horário de Brasília). Este arquivo é o primeiro a ser
lido ao retomar: ele diz o que está verificado, o que mudou, o que falhou de forma reproduzível,
o que falta testar e qual é o próximo comando útil.

## Último marco verificado

**M3 — Reliable nos dados de usuário, TRANSIENT_LOCAL em dados de usuário, fragmentação.** Portão
de comando verde nos quatro pacotes e em seus `examples/`: `blood check` ok, `blood lint` 0
achados, `blood test` em dev, `--seeds 0:64`, `--engine native` e `--release` (`blood_cdr` 18
testes, `blood_udp` 14, `blood_rtps` 67, `blood_dds` 46). Matriz G–K contra o CycloneDDS 0.11
(`cyclonedds-rust` @ `e3d368df`), processos novos: **G** Blood→Blood com 5000 e 40000 octetos
3/3 cada (12 e 90 DATA_FRAGs — exatamente os fragmentos enviados, nada reenviado); **H**
CycloneDDS→Blood 3/3 cada (5000 como um DATA; 40000 em 9 DATA_FRAGs, três datagramas de 10
fragmentos por amostra, sem NACK_FRAG nem retransmissão); **I** Blood→CycloneDDS 3/3 cada, com o
rastro do par no I3/40000 (30 DATAFRAGs de 1 fragmento, um ACKNACK confirmando por HEARTBEAT,
nenhum NACKFRAG); **J** leitor TRANSIENT_LOCAL dois segundos atrasado, 8/8 nos quatro
emparelhamentos (×2) e o controle VOLATILE sem nada (TIMEOUT, como esperado); **K** o CycloneDDS
como fragmentador (FragmentSize 1344 B, MaxMessageSize 14720 B, dumpado por ele mesmo).
Auditoria de independência limpa (AUDIT-01/02 também em M3: 76 arquivos `.blood`, só
`libc.so.6`, Blood→Blood de 40000 octetos sob `env -i`). Publicados por tag no GitHub:
`blood-rtps` **v0.3.0** (`4fc13f1`) e `blood-dds` **v0.2.0** (`e72655d`, dependências por tag);
um consumidor limpo adiciona do GitHub, trava e troca uma amostra tipada de 40000 octetos em 30
fragmentos (`docs/evidence/m3-publish.log`); os dois aparecem como "already listed" no formulário
do blood.so. Critério de avanço atendido, com uma pendência declarada herdada do M2: a captura
independente do Caso D (ENV-21). Evidências: `docs/evidence/m3-*.log`.

## O que foi feito neste trecho (de `a0ba5d4` até o fechamento do M3)

- **Fio e transições no `blood-rtps` (v0.3.0)**: `DATA_FRAG`/`HEARTBEAT_FRAG`/`NACK_FRAG` e
  `FragmentNumberSet` no fio (§§ 9.4.5.5/.8/.14, 8.3.5.7) com a validade de cada tabela;
  fragmentação como transições puras (§ 8.4.14.1): `set_fragmentation`, `fragment`, `on_data_frag`
  (remontagem em qualquer ordem e qualquer número de fragmentos por submensagem), `on_heartbeat_frag`,
  `on_nackfrag`, limites de remontagem (4 amostras, 1 MiB, 30 s) com expiração e `FragStats`.
- **Saudação e ACKNACK pré-emptivo**: um leitor que casa com um writer VOLATILE antes de qualquer
  escrita recebe um HEARTBEAT vazio dirigido a ele — o leitor do CycloneDDS inicia um writer
  VOLATILE no primeiro HEARTBEAT que vê e descarta o que veio antes (ENV-24, `ddsi_receive.c`); um
  ACKNACK pré-emptivo só é respondido com a amostra para um leitor que não a recebeu antes
  (`ReaderProxy.sent`) — G passou de 16/120 para 12/90 DATA_FRAGs.
- **Atraso de resposta (Tabela 8.77, T2/T5/T7; § 8.4.2.1 pede que o tempo seja ajustável)**: o
  leitor de dados de usuário responde a um HEARTBEAT ou HEARTBEAT_FRAG depois de
  `R::heartbeatResponseDelay` (500 ms, padrão da norma; `Options.response_delay_ns`), com o que
  faltar **naquele momento** — o HEARTBEAT pequeno ultrapassa os últimos datagramas de uma amostra
  grande, e responder na hora pedia fragmentos ainda a caminho (o CycloneDDS reenviava todos). A
  flag Final torna o HEARTBEAT apenas informativo. `Participant.reply_due` e o `poll` não esperam
  além do próximo vencimento.
- **Diagnóstico do caso H/40000 (o achado mais caro do marco)**: com o atraso também nos leitores
  **SEDP**, o leitor Blood casava 700 ms tarde — o CycloneDDS só envia o histórico SEDP a um leitor
  confiável depois do ACKNACK dele (`ddsi_writer_add_connection`, ENV-25) — e as três amostras
  chegavam antes de existir estado de leitor para o writer: nove datagramas decodificados inteiros,
  nenhum aplicado (`offered=0 held=0 matched=0` no rastro), recuperados só por reparo (90
  DATA_FRAGs). **Os leitores SEDP voltaram a responder na hora** (ENV-28); com isso o match precede
  os dados e H/40000 dá 9 DATA_FRAGs sem reparo. Para chegar lá: contadores do kernel (sem erro
  `Udp InErrors`/`RcvbufErrors`), uma sonda de rajada em `blood-udp` (`examples/probes/burst.blood`:
  em `10.255.255.254`, `lo` MTU 65536, todo tamanho até 65000 octetos cruza; em `127.0.0.1` nada
  acima de 1472 — ENV-27), um binário antigo num worktree e o rastro `DDS_TRACE=1` do assinante.
- **Texto normativo conferido linha a linha antes de citar**: baixei também a **DDS 1.4 formal**
  (180 páginas; `~/blooddds-lab/spec/dds14.txt`). `DURABILITY` é § 2.2.3.4 — a citação
  "§ 2.2.3.16" que eu tinha escrito para o leitor tardio TRANSIENT_LOCAL apontava para `LIFESPAN`
  e foi corrigida. No RTPS 2.5: Tabela 8.77 (T2/T5/T7), Tabela 8.44, § 8.4.14.1, § 8.4.2.1
  ("must be tunable"), § 8.7.2.2 ("volatile and transient-local durability do not affect the
  RTPS protocol").
- **Documentos com fatos verificados**: `docs/conformance.md` (seção M3: REL-03…07, DUR-01,
  DDS-04, SIM-02, INTEROP-G…K, ENV-24…28, PUB-03; AUDIT-01/02 e ENV-05 estendidos a M3; lacunas
  para M4–M6), `docs/interop.md` (exemplos `large_pub`/`large_sub`, variáveis, matriz G–K e o que
  as tentativas encontraram), `docs/architecture.md` (decisões em vigor do M3, limites),
  `docs/environment.md` (segundo texto normativo, ENV-27, o CycloneDDS como outro lado de dados
  grandes, fatos da linguagem de M3), `README.md` (status M3, dados grandes, `response_delay_ns`,
  instalação em v0.2.0/v0.3.0), `CHANGELOG.md` (0.2.0) e os dos pacotes (rtps 0.3.0 com a mudança
  de API de `on_heartbeat`/`on_heartbeat_frag`; udp com a sonda em `[Unreleased]`).

## O que está implementado

- `blood_cdr` 0.1.1 (`f8ea2f4`): XCDR1, vetores § 5.1 LE e BE byte a byte, recusas antes de
  ler/alocar, padding nos options do encapsulamento (XTypes 1.3 § 7.6.3.1.2).
- `blood_rtps` 0.3.0 (`4fc13f1`): tipos de fio, todas as submensagens (incl. as três de
  fragmento), listas de parâmetros, portas das Tabelas 9.15/9.16; confiabilidade como transições
  puras — história, proxies por leitor, ACKNACK pela norma, ACKNACK pré-emptivo atendido uma única
  vez, HEARTBEAT após reparo e como saudação, fragmentação e remontagem limitada com expiração,
  NACK_FRAG só para amostra parcialmente retida e só em resposta a HEARTBEAT/HEARTBEAT_FRAG, atraso
  de resposta com `on_timer`, flag Final.
- `blood_udp` 0.2.0 (`bebf8b2`; main em `a089512` com a sonda `burst`): recebimento classificado,
  reator de sockets e temporizadores sobre um `Poll`; simulador de rede com falhas programáveis e
  relógio virtual.
- `blood_dds` 0.2.0 (`e72655d`): QoS, listas de parâmetros, dados de descoberta em `PL_CDR_LE`, o
  participante puro (SPDP por unicast com lease e retirada; SEDP sobre a camada de confiabilidade,
  leitores SEDP respondendo na hora; casamento por tópico, tipo e QoS; dados de usuário confiáveis
  ou best-effort com KEEP_LAST; TRANSIENT_LOCAL em dados de usuário; `DATA_FRAG`s de 1344 octetos,
  um por datagrama de até 1472, remontagem e reparo; INFO_DST em todo datagrama; `reply_due`), o
  adaptador de execução (`DomainParticipant`, `Options.response_delay_ns`), a API tipada
  (`TypeSupport`, `Topic<T>`, `DataWriter<T>`, `DataReader<T>`), os exemplos `interop_pub`/`interop_sub`,
  `large_pub`/`large_sub` (com `DDS_TRACE=1` e o estado da remontagem) e `explicit_*` do M1.

## Publicação

| Repositório | Tag | Commit | blood.so |
|---|---|---|---|
| https://github.com/mzet97/blood-cdr | v0.1.0 / **v0.1.1** | `cfa1057` / `f8ea2f4` | listado ("already listed", Source listing em v0.1.0) |
| https://github.com/mzet97/blood-rtps | v0.1.0 / v0.2.0 / **v0.3.0** | `8b5f880` / `6a8a6c7` / `4fc13f1` | "mzet97/blood-rtps is already listed" (30/12 19h25); a página segue a checagem horária de tags |
| https://github.com/mzet97/blood-udp | v0.1.0 / **v0.2.0** | `f2a3fb2` / `bebf8b2` | listado (idem); main em `a089512` (sonda `burst`, sem nova tag) |
| https://github.com/mzet97/blood-dds | v0.1.0 / v0.1.1 / **v0.2.0** | `ef3920a` / `5d62100` / `e72655d` | **listado**: `/project/mzet97--blood-dds/` é uma Source listing (revisão `a0ba5d4`, a do M2, às 19h25); a checagem horária de tags leva a v0.2.0 |

Os quatro são públicos, MIT, com o tópico `blood-so`; as descrições do `blood-rtps` e do
`blood-dds` no GitHub citam agora a fragmentação e os dados grandes. Um consumidor limpo adiciona
`blood-dds` v0.2.0 do GitHub (e resolve `blood-rtps` v0.3.0, `blood-udp` v0.2.0, `blood-cdr`
v0.1.1), `blood pkg lock` → 4 verified, compila e troca uma amostra tipada de 40000 octetos em 30
fragmentos: `docs/evidence/m3-publish.log` (`bash docs/evidence/run-m3.sh publish` mais os metadados
do `gh`, as descrições e o formulário no final). Publicado e verificado em 30/12/2026, 19h20–19h27 (Brasília).

## Falhas reproduzíveis

Nenhuma pendente. Corrigidas neste trecho: os leitores SEDP com atraso de resposta (caso H
casando tarde); o HEARTBEAT_FRAG respondido na hora (NACK_FRAG por fragmentos a caminho); o ACKNACK
pré-emptivo reenviando a primeira amostra; a citação "§ 2.2.3.16"; um achado de lint
(`unused_local`) no commit de release do `blood-rtps`; o programa do consumidor em `run-m3.sh`
(`decode` recebia `[u8]`, o trait pede `Vec<u8>`). Do M1/M2 seguem válidos: datagrama acima de
**1472 octetos** não cruza o `loopback0` (ENV-17 — em `10.255.255.254` cruza, ENV-27), e não há
ordem de chegada entre sockets nem em rajada dentro de um mesmo socket (ENV-18, ENV-23).

## Pendências conhecidas

- **Captura do Caso D (ENV-21) — ação do dono**: `tshark` sem permissão em `lo`. Uma vez dentro do
  WSL, respondendo "Yes": `sudo usermod -aG wireshark zet && sudo dpkg-reconfigure
  wireshark-common`, depois `wsl --shutdown` no Windows; então `bash docs/evidence/run-m2.sh
  case-d` gera a captura e o dissector. Até lá D fica PARTIAL.
- **VendorId**: o fio anuncia `VENDORID_UNKNOWN {0,0}`; solicitar identificação de fornecedor à OMG
  é ação do dono. O CycloneDDS 0.11 aceita vendor 0 na versão 2.3 e casa.
- **Listagem no blood.so**: os quatro repositórios constam ("already listed"). Conferir depois da
  checagem horária de tags em que revisão as páginas `/project/mzet97--blood-rtps/` e
  `/project/mzet97--blood-dds/` ficaram (v0.3.0 / v0.2.0).
- **Lacunas declaradas do M3** (em `docs/conformance.md`, "Known gaps at the end of M3"): o writer
  empacota um fragmento por datagrama (§ 8.4.14.1 recomenda concatenar — o leitor aceita qualquer
  número); a remontagem guarda no máximo 4 amostras incompletas; o ACKNACK imediato de uma lacuna
  pode pedir fragmentos ainda a caminho quando uma amostra pequena ultrapassa uma grande.
- **Limite conhecido do núcleo**: uma retirada (STATUS_INFO) aplicada antes de o anúncio que ela
  retira ser reparado não é rastreada.
- **Mesmo host**: sem `SO_REUSEADDR` no std, Blood e CycloneDDS não dividem a porta multicast do
  SPDP; a descoberta é por unicast aos locators que o par anuncia e ao índice fixo do CycloneDDS
  (ENV-22), ver `docs/interop.md`.
- Multicast entre hosts no WSL2 (modo espelhado): não verificado; vai para o M6.
- Segundo host (servidor): o dono informa IP e SO quando o M6 começar.

## Testes restantes

No M3: nenhum além da captura do Caso D (bloqueada). Nenhuma linha de `docs/conformance.md` está em
FAIL; D está em PARTIAL por ENV-21; PUB-01/02/03 estão em PASS com a revisão das páginas do blood.so
pendente da checagem horária do site.

## Próximo comando útil

Começar o **M4** — chaves e instâncias (`PID_KEY_HASH`, CDR da chave + `std.crypto.md5` quando
maior que 16 octetos), registro, dispose/unregister pela API tipada (`PID_STATUS_INFO`), estados,
`Deadline`, `Liveliness`, `Lifespan`, `StatusCondition`/`ReadCondition`, `WaitSet`, listeners — por
TDD em `cd /mnt/d/TI/git/blood-rtps && blood test`, com as dependências do `blood_dds` de volta às
fontes locais `file://` para o desenvolvimento (edição dos dois `package.blood` + `blood pkg lock`),
e a tag seguinte prevista: `blood-dds` v0.3.0.
