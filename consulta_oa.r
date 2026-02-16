#!/usr/bin/env Rscript

# Consulta OpenAlex + ingestao incremental em Parquet
# Requer no .Renviron:
# - OPENALEX_KEY
# - OPENALEX_EMAIL (opcional, recomendado)

if (!requireNamespace("jsonlite", quietly = TRUE)) {
  stop("Pacote 'jsonlite' nao encontrado. Instale com install.packages('jsonlite').", call. = FALSE)
}

`%||%` <- function(x, y) {
  if (is.null(x) || length(x) == 0) y else x
}

clean_env_value <- function(x) {
  if (!nzchar(x)) return("")
  x <- trimws(x)
  x <- gsub("^\"(.*)\"$", "\\1", x)
  x <- gsub("^'(.*)'$", "\\1", x)
  trimws(x)
}

carregar_renviron_local <- function() {
  arquivos <- c(".Renviron", file.path(getwd(), ".Renviron"))
  for (arq in unique(arquivos)) {
    if (file.exists(arq)) {
      try(readRenviron(arq), silent = TRUE)
    }
  }
}

urlencode <- function(x) {
  utils::URLencode(as.character(x), reserved = TRUE)
}

build_url <- function(base_url, params) {
  parts <- vapply(
    names(params),
    function(k) paste0(urlencode(k), "=", urlencode(params[[k]])),
    character(1)
  )
  paste0(base_url, "?", paste(parts, collapse = "&"))
}

request_json <- function(url, tentativas = 5, pausa_base = 1) {
  ultimo_erro <- NULL
  for (i in seq_len(tentativas)) {
    resposta <- tryCatch(
      {
        txt <- readLines(url, warn = FALSE, encoding = "UTF-8")
        jsonlite::fromJSON(paste(txt, collapse = "\n"), simplifyVector = FALSE)
      },
      error = function(e) e
    )
    if (!inherits(resposta, "error")) return(resposta)
    ultimo_erro <- resposta
    Sys.sleep(pausa_base * i)
  }
  stop(
    sprintf("Falha ao consultar OpenAlex apos %d tentativas: %s", tentativas, ultimo_erro$message),
    call. = FALSE
  )
}

reconstruir_resumo <- function(abstract_inverted_index) {
  if (is.null(abstract_inverted_index) || length(abstract_inverted_index) == 0) return(NA_character_)
  posicoes <- unlist(abstract_inverted_index, use.names = FALSE)
  if (length(posicoes) == 0) return(NA_character_)

  tamanho <- max(as.integer(posicoes), na.rm = TRUE) + 1L
  palavras <- rep("", tamanho)

  for (termo in names(abstract_inverted_index)) {
    idx <- as.integer(abstract_inverted_index[[termo]]) + 1L
    idx <- idx[is.finite(idx) & idx >= 1L & idx <= tamanho]
    if (length(idx) > 0) palavras[idx] <- termo
  }

  resumo <- trimws(paste(palavras, collapse = " "))
  resumo <- gsub("\\s+", " ", resumo)
  if (!nzchar(resumo)) NA_character_ else resumo
}

collapse_unique <- function(x, sep = "; ") {
  x <- unique(x[nzchar(x)])
  if (length(x) == 0) NA_character_ else paste(x, collapse = sep)
}

normalizar_doi <- function(doi) {
  doi <- trimws(as.character(doi %||% ""))
  if (!nzchar(doi)) return(NA_character_)
  doi <- sub("^https?://(dx\\.)?doi\\.org/", "", doi, ignore.case = TRUE)
  if (!nzchar(doi)) NA_character_ else doi
}

extrair_journal <- function(w) {
  nome <- w$primary_location$source$display_name %||% ""
  if (!nzchar(nome)) nome <- w$host_venue$display_name %||% ""
  if (!nzchar(nome)) NA_character_ else nome
}

extrair_id_openalex <- function(id) {
  id <- trimws(as.character(id %||% ""))
  if (!nzchar(id)) return(NA_character_)
  sub("^https?://openalex\\.org/", "", id, ignore.case = TRUE)
}

extrair_autores <- function(authorships) {
  if (is.null(authorships) || length(authorships) == 0) return(NA_character_)
  autores <- vapply(authorships, function(a) a$author$display_name %||% "", character(1))
  collapse_unique(autores)
}

extrair_instituicoes_por_autor <- function(authorships) {
  if (is.null(authorships) || length(authorships) == 0) return(NA_character_)
  partes <- vapply(
    authorships,
    function(a) {
      autor <- a$author$display_name %||% "Autor sem nome"
      insts <- vapply(a$institutions %||% list(), function(i) i$display_name %||% "", character(1))
      inst_txt <- collapse_unique(insts, sep = " | ")
      if (is.na(inst_txt)) paste0(autor, ": Sem instituicao") else paste0(autor, ": ", inst_txt)
    },
    character(1)
  )
  collapse_unique(partes)
}

extrair_descritores <- function(concepts) {
  if (is.null(concepts) || length(concepts) == 0) return(NA_character_)
  nomes <- vapply(
    concepts,
    function(cn) {
      score <- cn$score %||% 0
      if (!is.null(score) && isTRUE(as.numeric(score) >= 0.3)) cn$display_name %||% "" else ""
    },
    character(1)
  )
  collapse_unique(nomes)
}

extrair_keywords <- function(keywords) {
  if (is.null(keywords) || length(keywords) == 0) return(NA_character_)
  nomes <- vapply(keywords, function(k) k$display_name %||% "", character(1))
  collapse_unique(nomes)
}

alinhar_colunas <- function(df, colunas) {
  if (is.null(df) || nrow(df) == 0) {
    out <- as.data.frame(setNames(rep(list(logical(0)), length(colunas)), colunas))
    return(out[FALSE, , drop = FALSE])
  }
  faltando <- setdiff(colunas, names(df))
  for (nm in faltando) df[[nm]] <- NA
  df[, colunas, drop = FALSE]
}

salvar_incremental_parquet <- function(tabela, caminho_parquet) {
  if (!requireNamespace("arrow", quietly = TRUE)) {
    stop("Pacote 'arrow' nao encontrado. Instale com install.packages('arrow').", call. = FALSE)
  }
  if (is.null(tabela) || nrow(tabela) == 0) return(invisible(0L))

  dir.create(dirname(caminho_parquet), recursive = TRUE, showWarnings = FALSE)

  agora <- as.POSIXct(Sys.time(), tz = "UTC")
  tabela$updated_at <- agora

  colunas_finais <- names(tabela)
  base_antiga <- NULL
  if (file.exists(caminho_parquet)) {
    base_antiga <- tryCatch(
      as.data.frame(arrow::read_parquet(caminho_parquet)),
      error = function(e) {
        stop(sprintf("Falha ao ler parquet existente em '%s': %s", caminho_parquet, e$message), call. = FALSE)
      }
    )
    colunas_finais <- unique(c(names(base_antiga), colunas_finais))
  }

  tabela <- alinhar_colunas(tabela, colunas_finais)
  if (!is.null(base_antiga)) base_antiga <- alinhar_colunas(base_antiga, colunas_finais)

  combinado <- if (is.null(base_antiga)) tabela else rbind(base_antiga, tabela)
  combinado <- combinado[!is.na(combinado$id_openalex) & nzchar(combinado$id_openalex), , drop = FALSE]

  ordem <- order(
    combinado$id_openalex,
    as.numeric(combinado$updated_at),
    decreasing = TRUE,
    na.last = TRUE
  )
  combinado <- combinado[ordem, , drop = FALSE]
  combinado <- combinado[!duplicated(combinado$id_openalex), , drop = FALSE]

  arrow::write_parquet(combinado, caminho_parquet)
  invisible(nrow(tabela))
}
library(lubridate)
consultar_openalex <- function(
  termos = c("masculinidades", "masculinidade", "masculinity", "masculinities", "normas masculinas"),
  ano_inicio = year(Sys.time())-1,
  ano_fim = year(Sys.time()),
  max_resultados = Inf,
  por_pagina = 200,
  salvar_parquet = TRUE,
  caminho_parquet = file.path("data", "openalex_works.parquet")
) {
  carregar_renviron_local()

  api_key <- clean_env_value(Sys.getenv("OPENALEX_KEY", unset = ""))
  email <- clean_env_value(Sys.getenv("OPENALEX_EMAIL", unset = ""))

  if (!nzchar(api_key)) {
    stop(
      paste(
        "OPENALEX_KEY nao esta definido.",
        "Confirme em .Renviron (raiz do projeto) no formato OPENALEX_KEY=seu_token."
      ),
      call. = FALSE
    )
  }
  if (!nzchar(email)) warning("OPENALEX_EMAIL nao esta definido. Consulta sem mailto.", call. = FALSE)

  termos <- unique(trimws(as.character(termos)))
  termos <- termos[nzchar(termos)]
  if (length(termos) == 0) stop("Informe ao menos um termo em 'termos'.", call. = FALSE)

  base_url <- "https://api.openalex.org/works"
  works <- list()
  por_pagina_efetivo <- as.integer(min(por_pagina, 200L))
  if (!is.finite(por_pagina_efetivo) || por_pagina_efetivo <= 0) por_pagina_efetivo <- 200L

  for (termo in termos) {
    filtro <- paste(
      paste0("title_and_abstract.search:", termo),
      paste0("from_publication_date:", sprintf("%d-01-01", ano_inicio)),
      paste0("to_publication_date:", sprintf("%d-12-31", ano_fim)),
      "type:article",
      sep = ","
    )
    cursor <- "*"
    usar_cursor <- TRUE
    pagina <- 1L

    repeat {
      params <- list(
        filter = filtro,
        sort = "publication_date:desc,relevance_score:desc",
        `per-page` = por_pagina_efetivo,
        api_key = api_key
      )
      if (isTRUE(usar_cursor)) {
        params$cursor <- cursor
      } else {
        params$page <- pagina
      }
      if (nzchar(email)) params$mailto <- email

      payload <- request_json(build_url(base_url, params))
      resultados <- payload$results %||% list()
      if (length(resultados) == 0) break

      works <- c(works, resultados)
      if (length(works) >= max_resultados) break

      if (isTRUE(usar_cursor)) {
        next_cursor <- payload$meta$next_cursor %||% NULL
        if (!is.null(next_cursor) && nzchar(as.character(next_cursor)) && !identical(next_cursor, cursor)) {
          cursor <- next_cursor
        } else {
          usar_cursor <- FALSE
          pagina <- 2L
        }
      } else {
        total <- suppressWarnings(as.integer(payload$meta$count %||% NA_integer_))
        if (!is.na(total) && (pagina * por_pagina_efetivo) >= total) break
        pagina <- pagina + 1L
      }
    }

    if (length(works) >= max_resultados) break
  }

  ids <- vapply(works, function(w) extrair_id_openalex(w$id %||% NA_character_), character(1))
  keep <- !duplicated(ids) & !is.na(ids)
  if (length(keep) > 0) works <- works[keep]
  if (length(works) > max_resultados) works <- works[seq_len(max_resultados)]

  tabela <- do.call(
    rbind,
    lapply(works, function(w) {
      data.frame(
        id_openalex = extrair_id_openalex(w$id %||% NA_character_),
        doi = normalizar_doi(w$doi %||% NA_character_),
        journal = extrair_journal(w),
        autores = extrair_autores(w$authorships %||% list()),
        titulo = w$display_name %||% NA_character_,
        ano_publicacao = as.integer(w$publication_year %||% NA_integer_),
        instituicao_autores = extrair_instituicoes_por_autor(w$authorships %||% list()),
        descritores = extrair_descritores(w$concepts %||% list()),
        palavras_chave = extrair_keywords(w$keywords %||% list()),
        resumo = reconstruir_resumo(w$abstract_inverted_index %||% list()),
        ano_inicio_consulta = as.integer(ano_inicio),
        ano_fim_consulta = as.integer(ano_fim),
        stringsAsFactors = FALSE
      )
    })
  )

  if (is.null(tabela) || nrow(tabela) == 0) {
    tabela <- data.frame(
      id_openalex = character(0),
      doi = character(0),
      journal = character(0),
      autores = character(0),
      titulo = character(0),
      ano_publicacao = integer(0),
      instituicao_autores = character(0),
      descritores = character(0),
      palavras_chave = character(0),
      resumo = character(0),
      ano_inicio_consulta = integer(0),
      ano_fim_consulta = integer(0),
      stringsAsFactors = FALSE
    )
  }

  if (isTRUE(salvar_parquet) && nrow(tabela) > 0) {
    n <- salvar_incremental_parquet(tabela, caminho_parquet)
    message(sprintf("Persistencia incremental em Parquet concluida: %d artigos processados em %s.", as.integer(n), caminho_parquet))
  }

  tabela
}

if (sys.nframe() == 0) {
  resultado <- consultar_openalex()
  print(resultado, row.names = FALSE)
}
