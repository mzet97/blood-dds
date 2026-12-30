# STATUS

Estado do BloodDDS em 2026-12-30, 05h30 (horário de Brasília). Este arquivo é o primeiro a ser
lido ao retomar: ele diz o que está verificado, o que mudou, o que falhou de forma reproduzível,
o que falta testar e qual é o próximo comando útil.

## Último marco verificado

**M2 — SPDP por unicast, SEDP confiável, API tipada, matriz A–F contra o CycloneDDS.** Portão
de comando verde nos quatro pacotes e em seus `examples/`: `blood check` ok, `blood lint` 0
achados, `blood test` em dev, `--seeds 0:64`, `--engine native` e `--release` (`blood_cdr` 18
testes, `blood_udp` 14, `blood_rtps` 41, `blood_dds` 35). A matriz interopera com o CycloneDDS
0.11 (`cyclonedds-rust` @ `e3d368df`): **B** Blood→Blood 3/3, **C** CycloneDDS→Blood 3/3,
**D** Blood→CycloneDDS 3/3 pela validação do destinatário, **E** domínio/tópico/tipo/QoS não
casam (E1–E4) e o controle positivo passa (E5), **F** par reiniciado (lease expira, GUID novo,
novo match). Auditoria de independência limpa (AUDIT-01/02). As quatro bibliotecas estão
publicadas no GitHub por tag: `blood-cdr` v0.1.1, `blood-rtps` v0.2.0, `blood-udp` v0.2.0 e
`blood-dds` v0.1.0 (e v0.1.1, a mesma biblioteca com a receita de instalação do README
corrigida) — o `blood_dds` declara as dependências por tag `https://`, e um consumidor
limpo as adiciona do GitHub e roda (`docs/evidence/m2-publish.log`). Critério de avanço
atendido, com uma pendência declarada: a captura independente do Caso D (ENV-21). Evidências:
`docs/evidence/m2-*.log`.

## O que foi feito neste trecho (de `cf0cd5a` até o fechamento do M2)

- **Quatro achados do `blood lint` no BloodDDS** (o gate anterior dizia "lint 0" e estava
  errado): `take_sample` do assinante com dois `bool` em função pública → `priv fn`; três
  helpers só de teste em `examples/types.blood` (`unwired_export`) → removidos, o teste chama
  as funções do trait direto. Agora 0 achados na raiz e em `examples/`.
- **Diagnóstico errado desfeito.** O commit `6c067d2` do `blood-rtps` havia trocado d2/d3 nas
  portas de usuário citando uma "Tabela 9.8" que a norma não tem. Baixei a norma formal
  (OMG DDSI-RTPS 2.5, PDF de 2022-07-01, 206 páginas) e conferi: Tabela 9.15 (built-in) e
  **Tabela 9.16** (usuário: multicast `+d2`, unicast `+d3 + 2·P`) — exatamente o código
  original — e o CycloneDDS fixado computa o mesmo (`ddsi_portmapping.c`). Restaurado
  (`f8b2f28`, `a606639`, `6a8a6c7`) **antes de qualquer tag**; a matriz inteira foi rodada de
  novo com o mapeamento da norma e passa igual — o lado Blood faz bind e anuncia a mesma porta,
  logo a troca não mudava nada no que a matriz exercita. O `CHANGELOG` do `blood-rtps` conta o
  desvio como ele foi.
- **Citações corrigidas contra o texto da norma**: `AckNack` é § 8.3.8.1 (Tabela 8.40 — "the
  sequence numbers that appear in the set indicate missing sequence numbers": bit ligado =
  faltante = pedido, confirmando a correção do bitmap), `InfoDestination` é § 8.3.8.8,
  `GuidPrefix_t` é § 9.3.1.1, dados de descoberta são § 10.3 (Tabela 10.1, `PL_CDR_LE`), o
  `kind` de reliability no fio é 1/2 por § 9.3.2.1 (nota 3 da Tabela 9.18) — ou seja, aquelas
  correções do M2 são **exigência da norma**, não apenas observação contra o CycloneDDS.
- **`blood_dds` consumível do GitHub.** O Blood 0.0.26 recusa dependência transitiva com
  `file://` ("only direct root dependencies may use local paths or file:// URLs"); as
  dependências do `blood_dds` (raiz e `examples/`) passaram a ser as tags publicadas
  (`https://github.com/mzet97/…`), `blood pkg lock` → 3 verified. Um consumidor declara
  `blood_udp` como dependência direta com `caps` **antes** de adicionar `blood-dds` (o
  `blood pkg add` para com "authority approval required (no files modified)" quando uma
  dependência transitiva precisa de `Grant`) e declara também `blood_rtps`/`blood_cdr`
  (referência a pacote não declarado é recusada) — está no README e em
  `docs/environment.md`; a forma com `Grant` escrito à mão também foi verificada.
- **Documentos reescritos com fatos verificados**: `docs/conformance.md` (ENV-22, ENV-23,
  AUDIT-01/02 do M2, DISC-03, REL-02, CDR-06, API-01, INTEROP-A…F, PUB-02), `docs/interop.md`
  (configuração fixa do CycloneDDS, as seis correções e o desvio, matriz, E e F),
  `docs/environment.md` (ENV-22: índice "none" do CycloneDDS; ENV-23: rajada sem ordem de
  chegada; fatos novos da linguagem; a fonte da norma), `docs/architecture.md` (**removidas**
  afirmações de um serviço `Transport` com camadas `.Live`/`.Memory` e de um `IdSource`
  injetado que não existem no código; o que existe: `Reactor` sobre `Poll` + `TimerHeap`, a
  `Network` simulada, prefixo de GUID por MD5 do instante de abertura), `README.md` (quick
  start e exemplo **compilados e executados** antes de escritos), `CHANGELOG.md`.

## O que está implementado

- `blood_cdr` 0.1.1 (`f8ea2f4`): XCDR1, vetores § 5.1 LE e BE byte a byte, recusas antes de
  ler/alocar, e a contagem de padding nos options do encapsulamento (XTypes 1.3 § 7.6.3.1.2).
- `blood_rtps` 0.2.0 (`6a8a6c7`): tipos de fio, cabeçalho, todas as submensagens, listas de
  parâmetros, portas das Tabelas 9.15/9.16; de codificador que nunca lê além da submensagem;
  vetor § 5.2 e as 64 truncações; confiabilidade como transições puras, bitmap do ACKNACK pela
  norma, ACKNACK preemptivo atendido, HEARTBEAT após reparo.
- `blood_udp` 0.2.0 (`bebf8b2`): recebimento classificado, reator de sockets e temporizadores
  sobre um `Poll`; simulador de rede com falhas programáveis e relógio virtual.
- `blood_dds` 0.1.0: QoS, listas de parâmetros, dados de descoberta em `PL_CDR_LE`, o
  participante puro (SPDP por unicast com lease e retirada; SEDP sobre a camada de
  confiabilidade; casamento por tópico, tipo e QoS; dados de usuário confiáveis ou best-effort
  com KEEP_LAST; INFO_DST em todo datagrama), o adaptador de execução (`DomainParticipant`), a
  API tipada (`TypeSupport`, `Topic<T>`, `DataWriter<T>`, `DataReader<T>`), os exemplos
  `interop_pub`/`interop_sub` com diagnóstico (`last_refusal`, `last_sedp`) e `explicit_*` do M1.

## Publicação

| Repositório | Tag | Commit | blood.so |
|---|---|---|---|
| https://github.com/mzet97/blood-cdr | v0.1.0 / **v0.1.1** | `cfa1057` / `f8ea2f4` | listado ("already listed", Source listing em v0.1.0); v0.1.1 entra na checagem horária |
| https://github.com/mzet97/blood-rtps | v0.1.0 / **v0.2.0** | `8b5f880` / `6a8a6c7` | listado (idem); v0.2.0 entra na checagem horária |
| https://github.com/mzet97/blood-udp | v0.1.0 / **v0.2.0** | `f2a3fb2` / `bebf8b2` | listado (idem); v0.2.0 entra na checagem horária |
| https://github.com/mzet97/blood-dds | **v0.1.0** / **v0.1.1** | `ef3920a` (evidências do M2) / `5d62100` | formulário enviado em 30/12 08:25Z: "is in the source check queue"; listagem após o próximo build |

`v0.1.1` é a mesma biblioteca de `v0.1.0` com o README corrigido: a receita de instalação da
`v0.1.0` mandava adicionar `blood-dds` primeiro e o `blood pkg add` para com exit 3; a tag já
estava enviada, então não foi movida — o `CHANGELOG` e o `m2-publish.log` contam isso.

Os quatro são públicos, MIT, com o tópico `blood-so`. Um consumidor limpo adiciona
`blood-dds` do GitHub nas duas tags (e as três bibliotecas que ele resolve), `blood pkg lock`
→ 4 verified, compila e troca duas amostras tipadas em loopback: `docs/evidence/m2-publish.log`
(`bash docs/evidence/run-m2.sh publish` mais os metadados do `gh` e o formulário no topo).
Publicado e verificado em 30/12/2026, 08h20–08h32Z.

## Falhas reproduzíveis

Nenhuma pendente. Corrigidas neste trecho: os 4 achados de lint; a troca d2/d3 das portas
(desfeita); as citações de cláusula erradas em comentários e documentos. Do M1 segue válido:
datagrama acima de **1472 octetos** não cruza o loopback deste WSL2 (MTU 1500; ENV-17), e não
há ordem de chegada entre sockets nem em rajada dentro de um mesmo socket (ENV-18, ENV-23).

## Pendências conhecidas

- **Captura do Caso D (ENV-21) — ação do dono**: `tshark` sem permissão em `lo`. Uma vez
  dentro do WSL, respondendo "Yes": `sudo usermod -aG wireshark zet && sudo
  dpkg-reconfigure wireshark-common`, depois `wsl --shutdown` no Windows; então
  `bash docs/evidence/run-m2.sh case-d` gera a captura e o dissector. Até lá D fica PARTIAL
  ("exit 0 e validado pelo destinatário", nunca "visto no fio").
- **VendorId**: o fio anuncia `VENDORID_UNKNOWN {0,0}`; solicitar identificação de fornecedor à
  OMG é ação do dono. Observado: o CycloneDDS 0.11 aceita vendor 0 na versão 2.3 e casa.
- **Listagem no blood.so**: os três do M1 já aparecem ("already listed", Source listings em
  v0.1.0, checados em 30/12). Falta conferir, depois do próximo build (a cada 4 h) e da
  checagem horária de tópicos: `blood-dds` em `https://blood.so/project/mzet97--blood-dds/` e
  as tags novas (cdr v0.1.1, rtps v0.2.0, udp v0.2.0) nas páginas dos três.
- **Mesmo host**: sem `SO_REUSEADDR` no std, Blood e CycloneDDS não dividem a porta multicast
  do SPDP; a descoberta é por unicast aos locators que o par anuncia e ao índice fixo do
  CycloneDDS (ENV-22), ver `docs/interop.md`.
- **Limite conhecido do núcleo**: uma retirada (STATUS_INFO) aplicada antes de o anúncio que ela
  retira ser reparado não é rastreada — o anúncio, quando chega, é aplicado como vivo.
- Multicast entre hosts no WSL2 (modo espelhado): não verificado; vai para o M6.
- Segundo host (servidor): o dono informa IP e SO quando o M6 começar.

## Testes restantes

No M2: nenhum além da captura do Caso D (bloqueada). Nenhuma linha de `docs/conformance.md`
está em FAIL; D está em PARTIAL por ENV-21, e PUB-01/PUB-02 estão em PASS com a listagem das
tags novas pendente do build do site.

## Próximo comando útil

Depois de confirmar a publicação em `docs/evidence/m2-publish.log` e a listagem em blood.so,
começar o **M3** — Reliable nos dados de usuário, TransientLocal e fragmentação
(`DATA_FRAG`/`HEARTBEAT_FRAG`/`NACK_FRAG`, remontagem limitada com expiração) — por TDD em
`cd /mnt/d/TI/git/blood-rtps && blood test`, com as dependências do `blood_dds` de volta às
fontes locais `file://` para o desenvolvimento (`git revert`/edição dos dois `package.blood` +
`blood pkg lock`), e as tags seguintes previstas: `blood-rtps` v0.3.0 e `blood-dds` v0.2.0.
