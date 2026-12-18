# The accounts the tests run with; tests/run.zsh points CC_CONF here. All made up.
CC_ACCOUNTS=(solo prime acme beta corp)
CC_MAIN_IS=prime
typeset -gA CC_EMAILS=( solo solo@example.test prime main@example.test acme acme@example.test )
CC_MANUAL=(corp)
CC_REPOS=$HOME/dev/Repositories
CC_SCRATCH=$HOME/dev/_scratch
CC_TAILNETS=(globex acme)
