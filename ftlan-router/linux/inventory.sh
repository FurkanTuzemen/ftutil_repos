# Sourced by bootstrap. Format is data, never evaluated as shell.
read_inventory() {
    local file=$1 line role name ip mac extra octet
    local -A used_mac=() used_ip=() used_name=() paths=()
    local -a links
    local link
    [[ -r $file ]] || { echo "Cannot read inventory: $file" >&2; return 1; }
    declare -gA adapters=()
    declare -ga devices=()
    policy=''
    ranking=''
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        read -r role name ip mac extra <<< "$line"
        case "$role" in
            ''|'#'*) continue ;;
            policy)
                [[ ! $policy && ! $mac ]] || return 1
                if [[ $name == ranked ]]; then
                    [[ $ip =~ ^(cell|wan|wifibak|cellwifi)(-(cell|wan|wifibak|cellwifi)){1,3}$ ]] || return 1
                    IFS=- read -ra links <<< "$ip"
                    for link in "${links[@]}"; do
                        [[ ! ${paths[$link]:-} ]] || return 1
                        paths[$link]=1
                    done
                    [[ ${paths[wan]:-} && ${paths[cell]:-} ]] || return 1
                    [[ ! ${paths[cellwifi]:-} || ${paths[wifibak]:-} ]] || return 1
                    ranking=$ip
                else
                    [[ ! $ip && ( $name == auto || $name == prefer5g ) ]] || return 1
                fi
                policy=$name
                continue ;;
            lan|vdsl|5g)
                [[ ! ${adapters[$role]:-} && ! $ip ]] || return 1
                mac=$name
                adapters[$role]=${mac,,} ;;
            device)
                [[ ! $extra && $name =~ ^[A-Za-z0-9][A-Za-z0-9-]{0,62}$ && $ip =~ ^192\.168\.50\.([1-9][0-9]{0,2})$ ]] || return 1
                octet=${ip##*.}
                (( octet >= 3 && octet <= 254 )) || return 1
                [[ ! ${used_ip[$ip]:-} && ! ${used_name[${name,,}]:-} ]] || return 1
                used_ip[$ip]=1; used_name[${name,,}]=1
                devices+=("$name $ip ${mac,,}") ;;
            *) return 1 ;;
        esac
        mac=${mac,,}
        [[ $mac =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ && ! ${used_mac[$mac]:-} ]] || return 1
        used_mac[$mac]=1
    done < "$file"
    [[ ${#adapters[@]} == 3 && -n $policy ]]
}
