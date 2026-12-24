overpass_request_text <- function (req) {
    paste (capture.output (print (req, redact_headers = FALSE)), collapse = "\n")
}

test_that ("authenticated queries do not depend on a public status endpoint", {
    old_options <- options (
        osmdata.base_url = get_overpass_url (),
        osmdata.overpass_auth = getOption ("osmdata.overpass_auth")
    )
    on.exit (options (old_options), add = TRUE)
    local_mocked_bindings (has_internet = function () TRUE, .package = "curl")

    url <- "https://example.test/api/interpreter"
    seen <- list ()
    mock <- function (req) {
        seen [[length (seen) + 1L]] <<- req
        if (!identical (req$url, url)) {
            return (httr2::response (405, url = req$url))
        }
        httr2::response (
            url = req$url, method = req$method,
            headers = list (`Content-Type` = "application/osm3s+xml"),
            body = charToRaw ("<osm version='0.6'></osm>")
        )
    }

    doc <- httr2::with_mocked_responses (mock, {
        set_overpass_url (url, api_key = "test-token")
        overpass_query ("[out:xml];node(1);out;", quiet = TRUE, wait = FALSE)
    })

    expect_s3_class (doc, "xml_document")
    expect_identical (get_overpass_url (), url)
    expect_length (seen, 1L)
    expect_identical (seen [[1L]]$method, "POST")
    expect_match (overpass_request_text (seen [[1L]]), "Bearer test-token", fixed = TRUE)
    expect_identical (seen [[1L]]$body$type, "form")
    expect_identical (
        utils::URLdecode (as.character (seen [[1L]]$body$data$data)),
        "[out:xml];node(1);out;"
    )
    expect_false (any (grepl ("test-token", capture.output (print (seen [[1L]])))))
})

test_that ("bearer credentials are bound to the selected interpreter", {
    old_options <- options (
        osmdata.base_url = get_overpass_url (),
        osmdata.overpass_auth = getOption ("osmdata.overpass_auth")
    )
    on.exit (options (old_options), add = TRUE)
    local_mocked_bindings (has_internet = function () TRUE, .package = "curl")

    first <- "https://interpreter.example.test/api/interpreter"
    second <- list_overpass_urls () [1L]
    responses <- function (req) {
        httr2::response (
            url = req$url,
            body = charToRaw ("Connected as: 1\nCurrent time: today\n2 slots available\n")
        )
    }
    seen <- list ()
    audit <- function (req) {
        seen [[length (seen) + 1L]] <<- req
        responses (req)
    }

    httr2::with_mocked_responses (audit, {
        expect_error (set_overpass_url ("invalid"), "must end with /interpreter")
        expect_error (set_overpass_url (first, api_key = ""), "non-empty bearer token")
        expect_error (
            set_overpass_url (sub ("https", "http", first), api_key = "token"),
            "HTTPS URL"
        )
        set_overpass_url (first, api_key = "token")
        expect_identical (get_overpass_url (), first)
        expect_identical (check_status (first)$status, 200L)
        expect_identical (check_status (second)$status, 200L)
        expect_true (overpass_status (quiet = TRUE)$available)
        set_overpass_url (second)
        expect_identical (get_overpass_url (), second)
        expect_identical (check_status (first)$status, 200L)
    })

    expect_identical (seen [[1L]]$url, "https://interpreter.example.test/api/status")
    expect_match (overpass_request_text (seen [[1L]]), "Bearer token", fixed = TRUE)
    expect_null (seen [[2L]]$headers$Authorization)
    expect_match (overpass_request_text (seen [[3L]]), "Bearer token", fixed = TRUE)
    expect_match (overpass_request_text (seen [[4L]]), "Bearer token", fixed = TRUE)
    expect_true (all (vapply (seen [5:7], function (req) {
        is.null (req$headers$Authorization)
    }, logical (1L))))
})

test_that ("a failed public URL change restores the authenticated endpoint", {
    old_options <- options (
        osmdata.base_url = get_overpass_url (),
        osmdata.overpass_auth = getOption ("osmdata.overpass_auth")
    )
    on.exit (options (old_options), add = TRUE)

    first <- "https://private.example.test/api/interpreter"
    second <- "https://public.example.test/api/interpreter"
    set_overpass_url (first, api_key = "test-token")
    status_error <- TRUE
    local_mocked_bindings (overpass_status = function (...) {
        if (status_error) stop ("status error")
        list ()
    })
    expect_error (set_overpass_url (second), "status error")
    expect_identical (get_overpass_url (), first)

    status_error <- FALSE
    expect_error (set_overpass_url (second), "overpass_url not valid")
    expect_identical (get_overpass_url (), first)
    req <- overpass_request (first)
    expect_match (overpass_request_text (req), "Bearer test-token", fixed = TRUE)
})

test_that ("keys within the address reach the status and interpreter URLs", {
    old_options <- options (
        osmdata.base_url = get_overpass_url (),
        osmdata.overpass_auth = getOption ("osmdata.overpass_auth")
    )
    on.exit (options (old_options), add = TRUE)
    local_mocked_bindings (has_internet = function () TRUE, .package = "curl")

    urls <- c (
        "https://example.test/test-key/api/interpreter",
        "https://example.test/api/interpreter?key=test-key"
    )
    status_urls <- c (
        "https://example.test/test-key/api/status",
        "https://example.test/api/status?key=test-key"
    )
    for (i in seq_along (urls)) {
        seen <- character ()
        mock <- function (req) {
            seen <<- c (seen, req$url)
            expect_null (req$headers$Authorization)
            if (identical (req$url, urls [i])) {
                return (httr2::response (
                    url = req$url,
                    headers = list (`Content-Type` = "application/osm3s+xml"),
                    body = charToRaw ("<osm version='0.6'></osm>")
                ))
            }
            httr2::response (url = req$url, body = charToRaw (
                "Connected as: 1\nCurrent time: today\n2 slots available\n"
            ))
        }
        messages <- capture_messages (httr2::with_mocked_responses (mock, {
            set_overpass_url (urls [i])
            overpass_query ("[out:xml];node(1);out;", wait = FALSE)
        }))

        expect_identical (unique (seen), c (status_urls [i], urls [i]))
        expect_false (any (grepl ("test-key", messages)))
        expect_null (getOption ("osmdata.overpass_auth"))
    }
})
