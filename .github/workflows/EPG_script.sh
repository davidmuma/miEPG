#!/bin/bash
# ============================================================================== 
# Script: miEPG.sh 
# Versión: 3.8
# Función: Combina múltiples XMLs, renombra canales, cambia logos y ajusta hora 
# ============================================================================== 

USER_AGENT="Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0"
export TARGET_TIMEZONE="Europe/Madrid"

sed -i '/^ *$/d' epgs.txt
sed -i '/^ *$/d' canales.txt

rm -f EPG_temp* canales_epg*.txt

epg_count=0

echo "─── DESCARGANDO EPGs ───"

while IFS=, read -r epg; do
	((epg_count++))
    extension="${epg##*.}"
    if [ "$extension" = "gz" ]; then
        echo " │ Descargando y descomprimiendo: $epg"
        if ! wget -q --user-agent="$USER_AGENT" -O EPG_temp00.xml.gz "$epg" || [ ! -s EPG_temp00.xml.gz ]; then
            echo " └─► ❌ ERROR: El archivo descargado está vacío o no se descargó correctamente"
            continue
        fi
        if ! gzip -t EPG_temp00.xml.gz 2>/dev/null; then
            echo " └─► ❌ ERROR: El archivo no es un gzip válido"
            continue
        fi
        if ! gzip -df EPG_temp00.xml.gz > EPG_temp00.xml; then
            echo " └─► ❌ ERROR: No se pudo descomprimir el archivo"
            continue
        fi
    else
        echo " │ Descargando: $epg"
        if ! wget -q --user-agent="$USER_AGENT" -O EPG_temp00.xml "$epg" || [ ! -s EPG_temp00.xml ]; then
            echo " └─► ❌ ERROR: El archivo descargado está vacío o no se descargó correctamente"
            continue
        fi
    fi
    if ! xmllint --format EPG_temp00.xml > EPG_temp00_formatted.xml || [ ! -s EPG_temp00_formatted.xml ]; then
        echo " └─► ❌ ERROR: El XML no está bien formado. Se descarta esta fuente."
        continue
    fi
    listado="canales_epg${epg_count}.txt"
    echo " └─► Generando listado de canales: $listado"
    echo "# Fuente: $epg" > "$listado"
    awk '
    /<channel / {
        match($0, /id="([^"]+)"/, a); id=a[1]; name=""; logo="";
    }
    /<display-name[^>]*>/ && name == "" {
        match($0, /<display-name[^>]*>([^<]+)<\/display-name>/, a);
        name=a[1];
    }
    /<icon src/ {
        match($0, /src="([^"]+)"/, a); logo=a[1];
    }
    /<\/channel>/ {
        print id "," name "," logo;
    }
    ' EPG_temp00_formatted.xml >> "$listado"
    cat EPG_temp00_formatted.xml >> EPG_temp.xml
done < epgs.txt

echo "─── PROCESANDO CANALES ───"

mapfile -t canales < canales.txt
for i in "${!canales[@]}"; do
    IFS=',' read -r old new logo offset <<< "${canales[$i]}"
    old="$(echo "$old" | xargs)"
    new="$(echo "$new" | xargs)"
    logo="$(echo "$logo" | xargs)"
    offset="$(echo "$offset" | xargs)"
    if [[ "$logo" =~ ^[+-]?[0-9]+$ ]] && [[ -z "$offset" ]]; then
        offset="$logo"
        logo=""
    fi
    canales[$i]="$old,$new,$logo,$offset"
done

# Leer etiquetas de variables.txt
etiquetas_sed=""
if [ -f variables.txt ]; then
    # Extrae lo que hay después de display-name=, quita espacios y separa por comas
    sufijos=$(grep "display-name=" variables.txt | cut -d'=' -f2 | sed 's/, /,/g')
    IFS=',' read -r -a array_etiquetas <<< "$sufijos"
    
    # Creamos una lista de comandos para sed (se insertarán en la línea 3 en adelante)
    linea_ins=3
    for etiq in "${array_etiquetas[@]}"; do
        etiq_clean=$(echo "$etiq" | xargs) # Limpia espacios
        if [ -n "$etiq_clean" ]; then
            etiquetas_sed="${etiquetas_sed}${linea_ins}i\  <display-name>${new} ${etiq_clean}</display-name>\n"
            ((linea_ins++))
        fi
    done
fi

for linea in "${canales[@]}"; do
    IFS=',' read -r old new logo offset <<< "$linea"
    contar_channel="$(grep -c "channel=\"$old\"" EPG_temp.xml)"
	if [ "${contar_channel:-0}" -gt 0 ]; then
	
        # 1. Extraer el logo original por si no hay uno nuevo en canales.txt
        logo_original=$(sed -n "/<channel id=\"${old}\">/,/<\/channel>/p" EPG_temp.xml | grep "<icon src" | head -1 | sed 's/^[[:space:]]*//')
        
        # 2. Definir qué logo usar (el nuevo o el extraído)
        logo_final=""
        if [ -n "$logo" ]; then
            logo_final="    <icon src=\"${logo}\" />"
        else
            logo_final="    $logo_original"
        fi

        # 3. Construir el nuevo archivo de canal desde cero (EPG_temp01.xml)
        echo "  <channel id=\"${new}\">" > EPG_temp01.xml
        
        # 4. Insertar los nombres basados en variables.txt
        # SIEMPRE ponemos el nombre base (haya o no variables.txt)
        echo "    <display-name>${new}</display-name>" >> EPG_temp01.xml
        if [ -f variables.txt ]; then
            sufijos=$(grep "display-name=" variables.txt | cut -d'=' -f2 | sed 's/, /,/g')
            IFS=',' read -r -a array_etiquetas <<< "$sufijos"
            
            for etiq in "${array_etiquetas[@]}"; do
                etiq_clean=$(echo "$etiq" | xargs)
                if [ -n "$etiq_clean" ]; then
                    echo "    <display-name>${new} ${etiq_clean}</display-name>" >> EPG_temp01.xml
                fi
            done
#        else
#            # Si no hay variables.txt, ponemos al menos el nombre base
#            echo "    <display-name>${new}</display-name>" >> EPG_temp01.xml
        fi

        # 5. Insertar el logo al final
        [ -n "$logo_final" ] && echo "$logo_final" >> EPG_temp01.xml
        echo '  </channel>' >> EPG_temp01.xml

        # Logs informativos
        if [ -n "$logo" ]; then
            echo " │ Nombre EPG: $old · Nuevo nombre: $new · Cambiando logo ··· $contar_channel coincidencias"
        else
            echo " │ Nombre EPG: $old · Nuevo nombre: $new · Manteniendo logo ··· $contar_channel coincidencias"
        fi

        cat EPG_temp01.xml >> EPG_temp1.xml
        sed -i '$!N;/^\(.*\)\n\1$/!P;D' EPG_temp1.xml

        sed -n "/<programme.*\"${old}\"/,/<\/programme>/p" EPG_temp.xml > EPG_temp02.xml
        sed -i '/<programme/s/\">.*/\"/g' EPG_temp02.xml
        sed -i "s# channel=\"${old}\"##g" EPG_temp02.xml
        sed -i "/<programme/a EPG_temp channel=\"${new}\">" EPG_temp02.xml
        sed -i ':a;N;$!ba;s/\nEPG_temp//g' EPG_temp02.xml
  
		# Desfase horario manual
		if [[ "$offset" =~ ^[+-]?[0-9]+$ ]]; then
			offset_horas="$offset"
		elif [[ -z "$offset" ]]; then
			offset_horas=0
		else
			echo " └─► ⚠️ Desfase no válido en $new. Se utilizará 0 horas."
			offset_horas=0
		fi

		if [[ "$offset_horas" -ne 0 ]]; then
			echo " └─► Convirtiendo a $TARGET_TIMEZONE | Desfase manual: $offset_horas horas"
		fi

		export OFFSET="$offset_horas"
		export NEW_CHANNEL="$new"
		export TARGET_TIMEZONE

		perl -MDate::Parse -MPOSIX=tzset,strftime -i'' -pe '
		BEGIN {
			$offset_sec = ($ENV{OFFSET} || 0) * 3600;
			$new_channel_name = $ENV{NEW_CHANNEL};

			# Establecer zona horaria de destino
			$ENV{TZ} = $ENV{TARGET_TIMEZONE};
			tzset();
		}

		if (/<programme start="(\d{14})(?: ?([+-]\d{4}|Z))?" stop="(\d{14})(?: ?([+-]\d{4}|Z))?" channel="[^"]+">/) {

			my ($start_time_str, $start_tz, $stop_time_str, $stop_tz) = ($1, $2, $3, $4);

			# Si no hay zona horaria, XMLTV considera UTC
			$start_tz = "+0000" if !defined($start_tz) || $start_tz eq "Z";
			$stop_tz  = "+0000" if !defined($stop_tz) || $stop_tz eq "Z";

			# Convertir fechas al formato que entiende Date::Parse
			my $start_fmt = substr($start_time_str, 0, 4) . "-" .
							substr($start_time_str, 4, 2) . "-" .
							substr($start_time_str, 6, 2) . " " .
							substr($start_time_str, 8, 2) . ":" .
							substr($start_time_str, 10, 2) . ":" .
							substr($start_time_str, 12, 2);

			my $stop_fmt = substr($stop_time_str, 0, 4) . "-" .
						   substr($stop_time_str, 4, 2) . "-" .
						   substr($stop_time_str, 6, 2) . " " .
						   substr($stop_time_str, 8, 2) . ":" .
						   substr($stop_time_str, 10, 2) . ":" .
						   substr($stop_time_str, 12, 2);

			# Interpretar las horas originales y obtener su instante real
			my $start = str2time("$start_fmt $start_tz");
			my $stop  = str2time("$stop_fmt $stop_tz");

			if (defined $start && defined $stop) {

				# Aplicar desfase manual
				$start += $offset_sec;
				$stop  += $offset_sec;

				# Convertir automáticamente a la zona horaria de destino
				my $start_formatted = strftime("%Y%m%d%H%M%S %z", localtime($start));
				my $stop_formatted  = strftime("%Y%m%d%H%M%S %z", localtime($stop));

				# Actualizar fechas y nombre del canal
				s/<programme start="[^"]+" stop="[^"]+" channel="[^"]+">/<programme start="$start_formatted" stop="$stop_formatted" channel="$new_channel_name">/;
			}
		}
		' EPG_temp02.xml
		  
        cat EPG_temp02.xml >> EPG_temp2.xml
  
    else
        echo "        Saltando canal: $old ··· $contar_channel coincidencias"
    fi
done

echo "─── PROCESANDO LIMITES TEMPORALES Y ACUMULACIÓN ───"

# 1. Leer variables de días desde variables.txt
dias_pasados=$(grep -m1 '^dias-pasados=' variables.txt 2>/dev/null | cut -d'=' -f2 | xargs)
dias_pasados=${dias_pasados:-0}

dias_futuros=$(grep -m1 '^dias-futuros=' variables.txt 2>/dev/null | cut -d'=' -f2 | xargs)
dias_futuros=${dias_futuros:-99}

# Comprobar que los valores sean números enteros positivos
if [[ ! "$dias_pasados" =~ ^[0-9]+$ ]]; then
    echo " ⚠️ dias-pasados no válido. Se utilizará 0."
    dias_pasados=0
fi

if [[ ! "$dias_futuros" =~ ^[0-9]+$ ]]; then
    echo " ⚠️ dias-futuros no válido. Se utilizará 99."
    dias_futuros=99
fi

# 2. Calcular fechas de corte (Formato XMLTV)
fecha_corte_pasado=$(TZ="$TARGET_TIMEZONE" date -d "$dias_pasados days ago 00:00" +"%Y%m%d%H%M%S")
fecha_corte_futuro=$(TZ="$TARGET_TIMEZONE" date -d "$dias_futuros days 02:00" +"%Y%m%d%H%M%S")

# 3. Incorporar histórico únicamente si dias-pasados es mayor que 0
touch EPG_temp2.xml

if (( dias_pasados > 0 )); then
    if [ -s epg_acumulado.xml ]; then
        echo " Rescatando programas de epg_acumulado.xml..."
        sed -n '/<programme/,/<\/programme>/p' epg_acumulado.xml >> EPG_temp2.xml
    fi
fi

echo " Limpieza Pasado: Manteniendo desde $fecha_corte_pasado ($dias_pasados días)"
echo " Limpieza Futuro: Limitando hasta $fecha_corte_futuro ($dias_futuros días)"

# 4. Filtro Perl: Eliminación de programas fuera de límites y duplicados
export FECHA_CORTE_PASADO="$fecha_corte_pasado"
export FECHA_CORTE_FUTURO="$fecha_corte_futuro"

perl -i -ne '
    BEGIN {
        $c_old = $ENV{FECHA_CORTE_PASADO};
        $c_new = $ENV{FECHA_CORTE_FUTURO};
        %visto = ();
        $pasados = 0;
        $futuros = 0;
        $duplicados = 0;
        $aceptados = 0;
    }

    if (/<programme start="(\d{14})[^"]+" stop="[^"]+" channel="([^"]+)">/) {
        $inicio = $1;
        $canal = $2;
        $llave = "$inicio-$canal";

        if ($inicio < $c_old) {
            $pasados++;
            $imprimir = 0;
        }
        elsif ($inicio > $c_new) {
            $futuros++;
            $imprimir = 0;
        }
        elsif ($visto{$llave}++) {
            $duplicados++;
            $imprimir = 0;
        }
        else {
            $aceptados++;
            $imprimir = 1;
        }
    }

    print if $imprimir;

    if (/<\/programme>/) {
        $imprimir = 0;
    }

    END {
        print STDERR " ─► Añadidos/Mantenidos: $aceptados\n";
        print STDERR " ─► Pasados eliminados: $pasados\n";
        print STDERR " ─► Futuros eliminados: $futuros\n";
        print STDERR " ─► Duplicados eliminados: $duplicados\n";
    }
' EPG_temp2.xml

# 5. Generar XML final
{
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo "<tv generator-info-name=\"miEPG\" generator-info-url=\"https://github.com/davidmuma/miEPG\">"

    # Insertar canales
    [ -f EPG_temp1.xml ] && cat EPG_temp1.xml

    # Insertar programas filtrados
    [ -s EPG_temp2.xml ] && cat EPG_temp2.xml

    echo '</tv>'
} > miEPG.xml

echo "─── VALIDACION FINAL DEL XML ───"

# Ejecutamos xmllint capturando todos los errores
# 2>&1 redirige los errores al flujo estándar para poder guardarlos en la variable
error_log=$(xmllint --noout miEPG.xml 2>&1)

if [ $? -eq 0 ]; then
    echo " │ El archivo XML está perfectamente formado."

    num_canales=$(grep -c "<channel " miEPG.xml)
    num_programas=$(grep -c "<programme " miEPG.xml)
    echo " └─► Canales: $num_canales | Programas: $num_programas"

    if (( dias_pasados > 0 )); then
        cp miEPG.xml epg_acumulado.xml
        echo " 📍 epg_acumulado.xml actualizado para la próxima sesión."
    fi
else
    echo " ❌ ERROR: Se han detectado fallos en la estructura del XML."
    echo "──────────────────────────────────────────────────────────────────"
    
    # Extraemos todos los números de línea únicos que reporta xmllint
    lineas_con_error=$(echo "$error_log" | grep -oP '(?<=miEPG.xml:)\d+' | sort -nu)

    echo "Resumen de líneas con errores:"
    for linea in $lineas_con_error; do
        # Buscamos el mensaje específico de xmllint para esa línea
        detalle=$(echo "$error_log" | grep "miEPG.xml:$linea:" | head -1 | cut -d':' -f3-)
        
        echo "📍 Línea $linea:"
        echo "   Error: $detalle"
        # Mostramos el contenido real de esa línea en el archivo
        contenido_linea=$(sed -n "${linea}p" miEPG.xml | xargs)
        echo "   Texto: \"$contenido_linea\""
        echo "───"
    done
    
    echo "──────────────────────────────────────────────────────────────────"
    echo " ⚠️ ADVERTENCIA: epg_acumulado.xml NO se ha actualizado."
fi

# Limpieza de archivos temporales de la sesión
rm -f EPG_temp* 2>/dev/null
echo "─── PROCESO FINALIZADO ───"
