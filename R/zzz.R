# nocov start
.onLoad <- function (libname, pkgname) { # nolint

    op <- options ()

    ## Added and edited code here by JimShady to use random API each time.

    available_apis <- list_overpass_urls ()
    base_url <- sample (available_apis, 1)

    if (interactive ()) {
        statuses <- lapply (available_apis, check_status)
        ok <- vapply (
            statuses,
            function (s) isTRUE (s$status == 200L),
            logical (1)
        )
        if (any (ok)) {
            base_url <- sample (available_apis [ok], 1)
        }
    }

    op.osmdata <- list (
        osmdata.base_url = base_url,
        osmdata.user_agent = paste (
            "osmdata", utils::packageVersion ("osmdata"),
            "(https://github.com/ropensci/osmdata)"
        )
    )

    ## End of code edited by JimShady

    toset <- !(names (op.osmdata) %in% names (op))
    if (any (toset)) {
        options (op.osmdata [toset])
    }
    invisible ()
}
# nocov end

.onAttach <- function (libname, pkgname) { # nolint
    msg <- paste0 (
        "Data (c) OpenStreetMap contributors,",
        " ODbL 1.0. https://www.openstreetmap.org/copyright\n",
        "connected to: ", get_overpass_url ()
    )
    packageStartupMessage (msg)
}

#' list_overpass_urls
#'
#' List public Overpass API URLs. These are mirrors sampled by default
#' when the package loads.
#'
#' For further details, see
#' <https://wiki.openstreetmap.org/wiki/Overpass_API#Public_Overpass_API_instances>
#' and <https://github.com/ropensci/osmdata/pull/149>.
#'
#' @return A character vector of Overpass API interpreter URLs.
#'
#' @family overpass
#' @examples
#' list_overpass_urls ()
#' @export
list_overpass_urls <- function () {
    c (
        "https://overpass-api.de/api/interpreter",
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
    )
}

#' get_overpass_url
#'
#' Return the URL of the specified overpass API. Default is
#' `https://overpass-api.de/api/interpreter/`.
#'
#' @return The overpass API URL
#'
#' @family overpass
#' @examples
#' get_overpass_url ()
#' @export
get_overpass_url <- function () {

    op <- options ()
    if (!"osmdata.base_url" %in% names (op)) {
        stop ("overpass can not be retrieved")
    } # nocov
    options ()$osmdata.base_url
}

.overpass_auth <- new.env (parent = emptyenv ())

overpass_api_key <- function (url) {
    credentials <- .overpass_auth$credentials
    if (identical (url, credentials$url)) credentials$key else NULL
}

#' set_overpass_url
#'
#' Set the URL of the specified overpass API. Possible APIs with global
#' coverage are returned by [list_overpass_urls()].
#'
#' For further details, see
#' <https://wiki.openstreetmap.org/wiki/Overpass_API>
#'
#' @param overpass_url The desired overpass API URL
#' @param api_key Optional bearer token for the selected HTTPS endpoint. Use
#'     `NULL` to select an endpoint without a token.
#' @details Authenticated queries use the response from the interpreter to
#'     handle rate limits. They work with providers that do not expose the
#'     public Overpass status endpoint. Store the token outside your R script,
#'     for example in an environment variable.
#' @return Invisibly returns `NULL`.
#' @family overpass
#' @examples
#' \dontrun{
#' set_overpass_url (list_overpass_urls () [1])
#' set_overpass_url (
#'     "https://api.fairwaymapper.com/api/interpreter",
#'     api_key = Sys.getenv ("OVERPASS_API_KEY")
#' )
#' }
#' @export
set_overpass_url <- function (overpass_url, api_key = NULL) {

    if (!grepl ("interpreter", overpass_url)) {
        stop ("overpass_url not valid - must end with /interpreter")
    }

    if (!is.null (api_key)) {
        if (!is.character (api_key) || length (api_key) != 1L ||
            is.na (api_key) || !nzchar (api_key) ||
            grepl ("[[:space:][:cntrl:]]", api_key)) {
            stop ("api_key must be a single non-empty bearer token")
        }
        url <- httr2::url_parse (overpass_url)
        if (!isTRUE (tolower (url$scheme) == "https") ||
            !isTRUE (nzchar (url$hostname)) ||
            !isTRUE (grepl ("/interpreter/?$", url$path))) {
            stop ("api_key requires an HTTPS URL ending in /interpreter")
        }
    }

    old_options <- options (osmdata.base_url = overpass_url)
    old_credentials <- .overpass_auth$credentials
    on.exit ({
        options (old_options)
        .overpass_auth$credentials <- old_credentials
    })
    .overpass_auth$credentials <- NULL

    if (is.null (api_key)) {
        st <- overpass_status (quiet = TRUE)
        if (!"available" %in% names (st)) {
            stop ("overpass_url not valid")
        }
    } else {
        .overpass_auth$credentials <- list (url = overpass_url, key = api_key)
    }

    on.exit (NULL)
    invisible ()
}
