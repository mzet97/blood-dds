# STATUS

Estado do BloodDDS em 2027-01-02, 4h00 (horário de Brasília). Este arquivo é o primeiro a ser
lido ao retomar: ele diz o que está verificado, o que mudou, o que falhou de forma reproduzível,
o que falta testar e qual é o próximo comando útil.

## Último marco verificado

**M4 — chaves e estados de instância, políticas temporizadas (Deadline, Liveliness, Lifespan),
condições, WaitSet e listeners.** Portão de comando verde nos quatro pacotes e em seus
`examples/`: `blood check` ok, `blood lint` 0 achados, `blood test` em dev, `--seeds 0:64`,
`--engine native` e `--release` (`blood_cdr` 18 testes, `blood_udp` 14, `blood_rtps` 78,
`blood_dds` 84). O Ciclo de vida com chave contra o CycloneDDS 0.11 nos dois sentidos: **G'**
Blood→Blood, **L1** escritor Blood → leitor CycloneDDS (a renascida da instância 2 chega com
`disposed_generation_count` 1 — a prova de que o dispose virou estado no par) e **L2** escritor
CycloneDDS → leitor Blood (o leitor vê o dispose, a renascida, o dispose e o unregister da 3 —
dispose domina: NOT_ALIVE_DISPOSED permanece — e o marcador). O trace mais fino do CycloneDDS no
L1 registra o conjunto de endpoints embutidos do participante Blood (`bes c3f`, os do Writer
Liveliness Protocol inclusos), a liveliness que os dois lados anunciam e **nenhuma escrita
descartada**. Duas correções normativas vieram do caso: `PID_STATUS_INFO` como o u32 de quatro
octetos da § 9.6.4.9 (um octeto era ilegível ao CycloneDDS, que descartava todo dispose como
"write without proper payload") e a fração de `Duration_t` arredondada ao nanosegundo (com
truncamento, escritor e leitor com o mesmo DEADLINE se recusavam em sockets reais). Evidências:
`docs/evidence/m4-*.log` (gate, lab, build, case-g, case-l1, case-l2, trace, audit).

Publicação (PUB-04 em PASS): `blood-rtps` **v0.4.0** (`af20d4b`) e `blood-dds` **v0.3.0**
(`0789b93` + evidências até `54f1de2`) no GitHub por tag; `run-m4.sh publish` passa — um
consumidor limpo adiciona os quatro pacotes por tag do GitHub, trava (`blood pkg lock`, 3
dependências verificadas), `blood check`/`blood lint` 0, constrói e troca uma amostra **com
chave** entre dois participantes (`sensor=3 centi_celsius=205 ALIVE`,
KeyHash `00000003…`) — `docs/evidence/m4-publish.log`. As páginas do blood.so continuam no ar
(200); a revisão com as tags novas depende da checagem horária do diretório (pendência do dono).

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

## O que foi feito no trecho anterior (fechamento do M3)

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

## O que foi feito no trecho do M4 (de `50405f4` até `3e39491`)

- **M4-b2 tipado**: `Sample<T>`/`SampleInfo`, `TypeSupport` com chave (`KeyWriter`,
  `is_keyed/key/from_key`), `register_instance`, `lookup_instance`, `get_key_value`, `dispose`,
  `unregister_instance` — em sockets reais entre dois processos.
- **M4-c no `blood_dds`**: as três políticas temporizadas com comportamento observável e testes
  em relógio virtual e em sockets reais — **Deadline** por instância e por endpoint
  (REQUESTED/OFFERED_DEADLINE_MISSED legíveis), **Liveliness** com lease por leitor, renovação
  por dados/HEARTBEAT com flag L (§ 8.7.2.2.3) e ParticipantMessageData, **WLP completo**
  (§ 8.4.13: automático a 4/5 do menor lease, manual após write/assert a no mínimo 1/3,
  `bes c3f` no anúncio, dispose do PMD retira o participante) e **Lifespan** com INFO_TS no DATA
  e no primeiro fragmento; as políticas no SEDP e na compatibilidade (INCOMPATIBLE_QOS nomeia a
  política); `Participant.timer_due` para o adaptador nunca dormir além do próximo timer.
- **M4-d**: `StatusKind`, SUBSCRIPTION/PUBLICATION_MATCHED e DATA_AVAILABLE; `WaitSet`
  (Guard/Status/ReadCondition por máscaras), `fired` puro e `DomainParticipant.wait`;
  `read_w_condition`/`take_w_condition`; o listener de § 2.2.4.3 como `fn` sem captura que
  responde um código contado em `stats.listener_acks`, com `poll_events` para quem não tem
  listener.
- **Correções achadas pelo caso L**: `PID_STATUS_INFO` de quatro octetos (§ 9.6.4.9; um octeto
  era invisível ao CycloneDDS — todo dispose virava "write without proper payload") e a fração
  de `Duration_t` arredondada (truncamento recusava escritor e leitor com o mesmo DEADLINE).
- **Evidências**: `docs/evidence/m4-*.log` (gate, lab, build, case-g, case-l1, case-l2, trace,
  audit) e `docs/conformance.md` com 19 linhas novas (KEY-01…PUB-04).

## Falhas reproduzíveis (histórico do M4, já corrigidas)

- **FIX-01**: `PID_STATUS_INFO` de um octeto — o trace do CycloneDDS registrava 3 escritas
  descartadas no L1; depois do fix, 0 e `disposed_generation_count` 1 na renascida.
- **FIX-02**: truncamento da fração de `Duration_t` — o teste tipado de DEADLINE falhava 4/4
  suítes em sockets reais; depois do arredondamento, verde em todas.
- **Flaky de casamento sob carga**: `wait_for_writer` de 5 s pode ser curto com a máquina
  carregada; os testes tipados fazem uma segunda tentativa antes de falhar.

## Testes restantes

No M4: nenhum — todas as linhas de `docs/conformance.md` estão em PASS (o Caso D do M2 segue
PARTIAL por ENV-21, ação do dono; a revisão das páginas do blood.so é checagem horária do
diretório).

## O que foi feito no início do M5

- **blood_idl** (`D:\TI\gitlood-idl`, commit `077a98d`): o lexer do subconjunto IDL 4.2
  (§ 7.2) — identificadores, inteiros, strings e caracteres com escapes, `::` como um token,
  comentários e linhas de pré-processador pulados, erros com o offset — e o parser: módulos
  aninhados, structs com `@key` e `@final/@appendable/@mutable`, enums com valores implícitos
  (do zero, contando) e explícitos (negativos inclusos), typedefs, strings limitadas
  (`string<N>`, sem limites = teto do gerador), sequências de um nível (`sequence<t>` e
  `sequence<t, N>`), nomes qualificados `a::b::Tipo`. Toda recusa nomeia o offset do token
  ofensor. Portão nos 4 modos verde (10 testes + 2 semeados, 64 sementes). Fuzz semeado
  achou e corrigiu 4 leituras além do fim no parser.

- **M5-b — o gerador** (`gen.blood` no blood_idl, commit `92b875f`): da AST ao código Blood —
  structs com o `@derive` decidido pelo tipo dos membros, o `impl TypeSupport` completo
  (encoder e decoder por `blood_cdr` na ordem de declaração, strings limitadas com o teto
  delas, sequências como u32 de contagem + elementos), a chave por `KeyWriter` sobre os
  membros `@key` em ordem, enums com os valores de fio da IDL, módulos aninhados dobrados no
  namespace, typedefs como apelidos nos pontos de uso. 16 testes do gerador verdes.
  **Prova ponta a ponta**: `Reading` gerada de `struct Reading { @key long sensor; long
  centi_celsius; };` construída como pacote contra o `blood-dds` v0.3.0 **por tag do GitHub** e
  trocou uma amostra com chave entre dois participantes (`sensor=3 centi_celsius=205 ALIVE`).

## O que foi feito no resto do M5 (até `dfa41b3`)

- **M5-c — XCDR2 no `blood_cdr` v0.2.0** (`d2ab683`): as encapsulações `0x0002`/`0x0003`
  lidas e escritas; um tipo **final** codifica exatamente como o XCDR1 (§ 7.4.4.1), o que
  muda é a encapsulação e os cabeçalhos; `write_dheader`/`read_dheader` (§ 7.4.4.3) e
  `write_emheader`/`read_emheader` (§ 7.4.4.4 — id nos 27 bits baixos, flag de tamanho no
  bit 28, tamanho inline nos 3 bits altos ou o u32 marcado depois); 20 testes, 4 modos
  verdes, publicada por tag.
- **M5-d — descoberta de tipos, o passo mínimo com o bloqueio honesto**: `PID_TYPE_INFORMATION`
  (0x0075, o id que o CycloneDDS fala — lido do fonte do par no laboratório) conhecido pelo
  leitor de parâmetros e carregado no `EndpointData` (`blood-rtps` **v0.4.1**). A EMISSÃO está
  **BLOQUEADA com o erro real**: um TypeInformation nominal fez o CycloneDDS recusar o
  anúncio inteiro ("invalid parameter list: pid 75 invalid" no trace do L1) e o casamento
  parou; o payload real exige a codificação XCDR2 do TypeObject (XTypes 1.3 § 7.2.4), cujo
  texto normativo não está no laboratório. Condição que libera: o dono traz o PDF formal da
  XTypes 1.3 (ação do dono, como os OMG anteriores). O caso L1 foi re-executado após a
  retirada da emissão: publisher exit 0, subscriber exit 0, `OK: 5 alive samples…`.
- **Publicação (PUB-05 em PASS)**: `blood-idl` **v0.1.0** (repositório público novo + tag),
  `blood-cdr` **v0.2.0**, `blood-dds` **v0.4.0**; o consumidor limpo por tag trava (5
  dependências verificadas), constrói e troca a amostra com chave
  (`docs/evidence/m5-publish.log`). Submissões no blood.so: pendência do dono (as páginas
  existentes continuam no ar).

## Próximo comando útil

Fechar o M5 na documentação (`docs/conformance.md` com as linhas TYPE-01 PARTIAL e IDL-01
PASS) e partir para o **M6** — medições (bench), o segundo host, a portabilidade Windows, o
Fast DDS como observador e a troca de `.Path` por `blood pkg add`. — `blood_idl` em `D:\TI\gitlood-idl` (lexer/parser do
subconjunto IDL 4.2: module, struct, enum, typedef, primitivos, bounded string, sequence,
`@key`, `@final/@appendable/@mutable`), o gerador em `blood-dds/tools` emitindo `.blood` com
`impl TypeSupport`, XCDR2 no `blood_cdr` (DHEADER/EMHEADER; final compatível com XCDR1) e a
descoberta de tipos por etapas (`PID_TYPE_INFORMATION` mínimo, TypeLookup); comparar com o IDLC
do CycloneDDS. Tag prevista: `blood-idl` v0.1.0 (publicar+submeter), `blood-cdr` v0.2.0,
`blood-dds` v0.4.0.
