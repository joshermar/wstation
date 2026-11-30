#!/bin/sh

set -eu

print_real() {
	if [ "$1" -ge 0 ]; then
		millis="$1"
		sign=''
	else
		millis=$(( $1 * -1 ))
		sign='-'
	fi
	# Print real value rounding to 2 decimals
	printf "%.2f\n" "${sign:-}$((millis/1000)).$(printf '%03d' $((millis%1000)))"
}

TEMP="$(cat "$SENSOR_TEMP")"
FAHR="$(( TEMP * 9 / 5 + 32000 ))"
RHUM="$(cat "$SENSOR_RHUM")"

# /json
if [ "${0##*/}" = json ]; then
	echo "Content-Type: application/json; charset=utf-8"
	echo "Access-Control-Allow-Origin: *"
	echo ""
	echo "{\"temp\": $(print_real $TEMP), \"rhum\": $(print_real $RHUM)}"
	exit 0
fi

# Default page
cat <<EOF
Content-type: text/plain; charset=utf-8

Temp: $(print_real $TEMP)°C / $(print_real $FAHR)°F
Humidity: $(print_real $RHUM)%
EOF
