# Consulta OpenAlex: Masculinidades

Coleta artigos da OpenAlex, filtra por intervalo de anos dinâmico e persiste em **Parquet incremental** (upsert por `id_openalex`).

## Objetivo
- Consultar artigos por termos de busca.
- Filtrar por `ano_inicio` e `ano_fim`.
- Atualizar base local sem duplicar artigos.
- Executar automaticamente toda semana via `systemd --user`.

## Estrutura do projeto
- `consulta_oa.r`: script principal (coleta + transformação + persistência).
- `data/openalex_works.parquet`: base consolidada incremental (não versionada).
- `run_openalex.sh`: execução operacional com lock e log.
- `install_timer.sh`: instala/ativa `service` e `timer`.
- `systemd/openalex.service`: unidade de execução.
- `systemd/openalex.timer`: agenda semanal.
- `.Renviron`: credenciais (`OPENALEX_KEY`, `OPENALEX_EMAIL`).

## Como o código funciona
## 1) Configuração
- Lê `.Renviron` com `carregar_renviron_local()`.
- Exige `OPENALEX_KEY`.
- Usa `OPENALEX_EMAIL` opcionalmente.

## 2) Consulta OpenAlex
- Função principal: `consultar_openalex(...)`.
- Parâmetros:
  - `termos`
  - `ano_inicio`, `ano_fim`
  - `max_resultados` (padrão `Inf`)
  - `por_pagina` (até 200)
  - `salvar_parquet`
  - `caminho_parquet`

## 3) Paginação
- Tenta paginação por `cursor`.
- Se `next_cursor` não evoluir, entra fallback por `page`.
- Continua até esgotar resultados ou atingir `max_resultados`.

## 4) Transformação
Cada artigo vira uma linha com:
- `id_openalex`, `doi`, `journal`, `autores`, `titulo`, `ano_publicacao`
- `instituicao_autores`, `descritores`, `palavras_chave`, `resumo`
- `ano_inicio_consulta`, `ano_fim_consulta`

## 5) Atualização incremental em Parquet
Função `salvar_incremental_parquet(tabela, caminho_parquet)`:
1. Adiciona `updated_at` na carga nova.
2. Lê parquet existente (se houver).
3. Alinha colunas entre base antiga e nova.
4. Faz append (`rbind`).
5. Remove `id_openalex` inválido.
6. Ordena por `id_openalex` + `updated_at` desc.
7. Remove duplicados mantendo o mais recente por `id_openalex`.
8. Regrava `data/openalex_works.parquet`.

## Agendamento semanal
Instalar/ativar:

```bash
./install_timer.sh
```

Esse script:
- copia arquivos para `~/.config/systemd/user/`
- executa `systemctl --user daemon-reload`
- ativa `openalex.timer`

Timer atual:
- segunda-feira às 07:00 (`OnCalendar=Mon 07:00`)
- `Persistent=true` (se o PC estiver desligado no horário, executa ao voltar)

## Execução manual
```bash
Rscript consulta_oa.r
```

## Logs e monitoramento
```bash
tail -f logs/openalex.log
journalctl --user -u openalex.service -n 100 --no-pager
systemctl --user list-timers | rg openalex
```

## Requisitos
- R
- Pacotes:
  - `jsonlite`
  - `lubridate`
  - `arrow`

## Observações
- O arquivo `sql/openalex_schema.sql` é legado da versão antiga com PostgreSQL.
- O fluxo atual não depende de PostgreSQL.

