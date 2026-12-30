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
  do SPDP; a descoberta local do M2 será por peers unicast (ver `docs/interop.md`).
- Multicast entre hosts no WSL2 (modo espelhado): não verificado; vai para o M6.
- Commit `e3d368df1b1f` do `cyclonedds-rust` não existe localmente: precisa de rede para o clone
  em M2.
- Segundo host (servidor): o dono informa IP e SO quando o M6 começar.

## Testes restantes

Nenhum bloqueia o avanço do M1. A partir do M2, cada linha de `docs/conformance.md` (DISC,
REL, API, QOS, SIM, MODEL, INTEROP) vira teste.

## Próximo comando útil

Começar o M2 pela confiabilidade no `blood_rtps`: o teste que falha é "um leitor que perde a
primeira amostra recebe o reparo depois de ACKNACK e HEARTBEAT" (REL-01), em
`cd /mnt/d/TI/git/blood-rtps && blood test`; em paralelo, clonar o laboratório
(`~/blooddds-lab/cyclonedds-rust` @ `e3d368df1b1f`) e construir `interop_pub`/`interop_sub`.
