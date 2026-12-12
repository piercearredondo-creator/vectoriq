# VectorIQ: datos para el modelo de dengue (mapa de calor) y la capa de inundaciones

Revisado el 2026-12-12. Cada fuente se abrió o se consultó ese día; las cifras salen de esas consultas, no de memoria.
Ámbito: Lima Metropolitana (43 distritos, ubigeo `1501xx`) y Callao (7, `0701xx`).

## Resumen

- **Casos de dengue:** el dataset abierto del CDC-MINSA trae un caso por fila, con ubigeo del lugar probable de infección y semana de inicio de síntomas, de 2000 a 2025 (SE 53). **No incluye 2026.** Lo de 2026 solo está en la sala situacional del CDC, que tiene botones de descarga manual.
- **En Lima casi toda la señal está en 3 temporadas:** 30 628 casos en 2023, 79 796 en 2024 y una nueva epidemia en 2026. Antes de 2020, menos de 500 casos al año. Entrenar solo con Lima da muy pocos brotes para aprender; conviene entrenar con los distritos de toda la costa y evaluar en Lima (ver «Enfoque de ML»).
- **Clima:** Open-Meteo entrega ERA5 histórico, pronóstico a 16 días y pronóstico estacional a 45 días, sin clave. Verificado con San Juan de Lurigancho.
- **Inundaciones:** hay tres fuentes por distrito y fecha que se pueden automatizar: decretos de emergencia por lluvias (SUNASS, 2017, 2023 y 2024), emergencias de INDECI (2003‑2018) y el caudal diario de los ríos (GloFAS: el Rímac sale bien, el Chillón y el Lurín no). Los mapas de CENEPRED ya no están abiertos por API: hoy piden un token, así que solo quedan el visor y los PDF.
- **Contexto actual:** El Niño está fuerte. El índice ONI de set‑nov 2026 es +2.73 y la anomalía semanal de Niño 1+2 al 02‑dic‑2026 es +6.4 °C (NOAA). En la SE 47 de 2026 hubo 9 069 casos en el país, entre 6 y 8 veces lo de esa misma semana en 2021‑2024.

## 1. Focos de dengue (variable objetivo)

### 1.1 Dataset abierto CDC-MINSA (histórico 2000–2025)

| Campo | Valor verificado |
|---|---|
| Página | https://www.datosabiertos.gob.pe/dataset/vigilancia-epidemiol%C3%B3gica-de-dengue |
| Archivo | https://www.datosabiertos.gob.pe/sites/default/files/datos_abiertos_vigilancia_dengue_2000_2025_0.csv |
| Tamaño / fecha | 112.4 MB · Last-Modified 2026-10-22 · licencia ODC-BY |
| Filas | 1 065 274 casos (un caso por fila), hasta 2025 SE 53 |
| Columnas | `departamento, provincia, distrito, localidad, enfermedad, ano, semana, diagnostic, tipo_dx, diresa, ubigeo, localcod, edad, tipo_edad, sexo` |
| Codificación | Latin-1 (en UTF-8 la Ñ sale mal) |

- `ubigeo` es el **lugar probable de infección** (6 dígitos INEI) y `semana` es la **semana de inicio de síntomas**. Para el modelo: contar filas por `(ubigeo, ano, semana)` y rellenar con 0 las semanas sin casos.
- `tipo_dx`: C confirmado, P probable, S sospechoso. En Lima y Callao hay 115 595 C y 339 P.
- El portal bloquea `curl` con un WAF (HTTP 418). Hay que bajarlo desde el navegador o con un User-Agent de navegador.

**Lima Metropolitana + Callao, casos por año** (calculado sobre el CSV completo):

| Año | 2017 | 2020 | 2021 | 2022 | **2023** | **2024** | 2025 |
|---|---|---|---|---|---|---|---|
| Casos | 367 | 354 | 1 151 | 933 | **30 628** | **79 796** | 1 290 |
| Semanas-distrito con ≥1 caso | 86 | 83 | 165 | 194 | 1 129 | 1 203 | 315 |

En 2023 y 2024, alrededor del 45 % de las 2 600 semanas-distrito (50 distritos × 52 semanas) tuvieron casos; en los demás años, más del 90 % son ceros.

**Distritos con más casos acumulados (2000–2025):** Comas 150110 (14 744), San Juan de Lurigancho 150132 (13 528), Carabayllo 150106 (7 842), Puente Piedra 150125 (7 455), Independencia 150112 (7 215), Ate 150103 (6 775), Villa María del Triunfo 150143 (6 446), Ventanilla 070106 (6 035), San Martín de Porres 150135 (5 880), Lurigancho 150118 (5 555), San Juan de Miraflores 150133 (4 975), Rímac 150128 (3 522).

### 1.2 Sala situacional CDC (2026, semanal)

- URL: https://www.dge.gob.pe/sala-situacional-dengue/, que redirige a `app7.dge.gob.pe/maps2/shiny_metaxenicas_web/`.
- Datos hasta la SE 47 de 2026 (corte 28‑11‑2026, actualizado el 03‑12‑2026). Filtros por año, enfermedad, departamento, provincia y distrito. Pestañas: Tendencias, Tablas, Mapas y EESS, con 16 botones «Descargar».
- 2026 a nivel país hasta la SE 47: 136 679 casos (68.6 % confirmados, 31.4 % probables), 194 defunciones. Departamento de Lima: 14 247 casos.
- **Ojo:** en 2026 hay 31 % de casos probables, mientras que en 2025 fueron 0.5 %. Para que las dos fuentes sean comparables, hay que contar C+P en ambas.
- Es una app Shiny: la descarga es manual y por filtro. Para la demo hay que bajar a mano la serie semanal 2026 de los 50 distritos (o del departamento, si la tabla trae el detalle por distrito).

### 1.3 Población (denominador para la tasa por 100 mil)

| Fuente | Estado |
|---|---|
| INEI, *Población total proyectada al 30 de junio, por departamento, provincia y distrito, 2018–2026* (XLSX, ~212 KB): https://www.gob.pe/institucion/inei/informes-publicaciones/6894980 | gob.pe bloquea el acceso automatizado (HTTP 418) → **descarga manual** |
| MINSA REUNIS, *Población Total Estimada 2026*: https://www.minsa.gob.pe/reunis/?op=1&niv=5&tbl=1 | Viene en un Tableau incrustado; también es manual |
| SUNASS, dataset de decretos (sección 3.1) | Trae la columna `POBLACION`, pero solo de los distritos con decreto |

## 2. Variables explicativas

### 2.1 Clima: Open-Meteo (gratis, sin clave, CC BY 4.0, hasta 10 000 llamadas al día)

| Uso | Endpoint | Verificado |
|---|---|---|
| Histórico (ERA5 / ERA5-Land, ~9–11 km, desde 1940, con unos 5 días de retraso) | `https://archive-api.open-meteo.com/v1/archive?latitude=..&longitude=..&start_date=..&end_date=..&daily=temperature_2m_mean,temperature_2m_max,temperature_2m_min,precipitation_sum,relative_humidity_2m_mean,dew_point_2m_mean&timezone=America/Lima` | Sí: SJL, de febrero a abril de 2023, con las 6 variables |
| Pronóstico a 16 días | `https://api.open-meteo.com/v1/forecast?...&forecast_days=16` | Sí: del 12 al 27 de diciembre de 2026 |
| Pronóstico estacional (ensamble, 45 días o más) | `https://seasonal-api.open-meteo.com/v1/seasonal?...&forecast_days=45` | Sí: 45 días con varios miembros del ensamble |

- Hacer una llamada por centroide de distrito (50 llamadas en total) y agregar por semana epidemiológica.
- **Limitación:** ERA5 casi no registra la lluvia de la costa de Lima. En SJL marcó 49 mm entre febrero y abril de 2023, a pesar del ciclón Yaku. Para el dengue en Lima sirven más la temperatura, la humedad y el punto de rocío. La lluvia que provoca desbordes cae en la sierra; esa señal se mide con el caudal (sección 3.3).
- No hace falta CHIRPS: la ruta diaria de 2026 de CHIRPS 2.0 devuelve 404.

### 2.2 El Niño (ENSO)

| Serie | URL | Verificado |
|---|---|---|
| Niño 1+2, semanal (TSM y anomalía; la región más cercana a la costa peruana) | https://www.cpc.ncep.noaa.gov/data/indices/wksst9120.for | Sí: 02DEC2026 → 28.7 °C, anomalía **+6.4** |
| ONI (trimestral móvil) | https://www.cpc.ncep.noaa.gov/data/indices/oni.ascii.txt | Sí: SON 2026 → **+2.73** |
| ICEN (índice costero de ENFEN/IGP) | `met.igp.gob.pe/datos/icen.txt` responde 404 | Sacarlo a mano de los comunicados de ENFEN |

### 2.3 Agua y saneamiento (riesgo de criaderos)

| Dataset | Detalle | Verificado |
|---|---|---|
| SEDAPAL, *Catastro de conexiones de agua y alcantarillado*: https://www.datosabiertos.gob.pe/sites/default/files/DataSet-Conexiones-APO-ALC-SEDAPAL.csv | Por `UBIGEO` y tarifa: `CONEXIONES_AGUA, CONEXIONES_ALCANTARILLADO`. Corte 2026‑05 | Sí. Dividiendo las conexiones domésticas entre la población se obtiene un **proxy de cobertura** |
| SUNASS, *Orientaciones a usuarios* (CSV de ~1 MB en datosabiertos) | Por `UBIGEO` y mes: `PROB_OPERACIONAL`, que agrupa falta de agua, cortes y aniegos | Sí: de 2021‑01 a 2023‑05, 50 distritos de Lima y Callao, 19 230 casos operacionales. Sirve como **proxy de cortes de agua**, aunque solo llega hasta mayo de 2023 |
| SUNASS, decretos de emergencia (sección 3.1) | `COB_AGUA` (% de cobertura) y `CONT_HD` (horas al día de servicio), por distrito | Sí, pero solo para los distritos con decreto |
| Censo 2017 (REDATAM): https://censos2017.inei.gob.pe/redatam/ | % de viviendas sin red pública y % que almacenan agua | Manual. El Censo 2025 ya tiene resultados por distrito; falta revisar si se pueden descargar |

### 2.4 Límites distritales (para el mapa)

| Archivo | Detalle |
|---|---|
| `https://raw.githubusercontent.com/juaneladio/peru-geojson/master/peru_distrital_simple.geojson` (1.9 MB) | 1 834 distritos con `IDDIST` (ubigeo). **Recomendado.** Filtrado a `1501`/`0701` quedan 49 (límites INEI 2007): falta Mi Perú (070107, creado en 2014) |
| `https://raw.githubusercontent.com/joseluisq/peru-geojson-datasets/master/lima_callao_distritos_simple.geojson` (144 KB) | Los 50 distritos (fuente IGN), pero **sin ubigeo**: hay que cruzarlos por nombre |
| Capa INEI 2025 en el ArcGIS del PNUD | Responde 503 sin acceso, así que no se usa |

## 3. Capa de inundaciones

Lo decidido el 2026-12-12 sigue en pie: **la capa es una alerta por reglas que sube el semáforo del distrito durante 2 a 4 semanas; no es una variable entrenada.** En Lima hubo muy pocos eventos (2017, 2023 y quizá 2024) como para aprender de ellos.

### 3.1 SUNASS: distritos declarados en emergencia por riesgos hídricos ⭐

- https://www.datosabiertos.gob.pe/dataset/distritos-declarados-en-estado-de-emergencia-por-riesgos-asociados-recursos-h%C3%ADdricos-sunass
- CSV: https://www.datosabiertos.gob.pe/sites/default/files/DSHidricos_Dataset.csv (5 MB, Latin-1, 9 538 filas)
- Columnas: `ID, DEPARTAMENTO, PROVINCIA, DISTRITO, UBIGEO, POBLACION, COB_AGUA, CONT_HD, DS_EMERG, ANIO, CORREL, FECHA_INICIO, PLAZO_DIAS, FECHA_FINAL, DESC_BREVE, DESC_DET`
- Cubre del 2017‑01‑25 al 2024‑05‑08 (años 2017, 2023 y 2024). En Lima y Callao: 152 filas y 34 distritos (20 en 2017, 130 en 2023, 2 en 2024). Las causas son lluvias intensas, peligro inminente y sus prórrogas.
- Uso: el decreto da el periodo `[FECHA_INICIO, FECHA_FINAL]` por ubigeo. Con eso se puede marcar `emergencia_lluvias_activa` y `semanas_desde_emergencia`, y revisar si el dengue subió 2 a 6 semanas después (por ejemplo, 2017 y 2023 frente a otros años).

### 3.2 INDECI: emergencias históricas (SINPAD)

- https://www.datosabiertos.gob.pe/dataset/emergencias-hist%C3%B3ricas-registradas-por-el-indeci
- Un `.xls` por año de 2003 a 2018 (`/sites/default/files/Emergencias{AÑO}.xls`) y un shapefile de 2007. Incluye 2017 (Niño Costero).
- Faltan 2019–2026 en datos abiertos. La página de transparencia de INDECI en gob.pe también bloquea el acceso automatizado.

### 3.3 Caudal de ríos: GloFAS en Open-Meteo (sin clave)

- `https://flood-api.open-meteo.com/v1/flood?latitude=..&longitude=..&daily=river_discharge&start_date=..&end_date=..` (GloFAS v4, de 1984 hasta 7 meses de pronóstico, en m³/s)
- Máximos mensuales verificados:

| Punto (celda) | Mediana 2016–26 | 2017‑03 | 2023‑03 | 2024‑02 | ¿Sirve? |
|---|---|---|---|---|---|
| Rímac, desembocadura (-12.025, -77.025) | 53.6 | 145.9 | 117.0 | 201.8 | **Sí** |
| Rímac, Chosica (-11.925, -76.675) | 25.3 | 52.3 | 53.6 | 107.4 | **Sí** |
| Cerca de Cieneguilla (-12.075, -76.775) | 21.4 | 90.0 | 61.4 | 61.8 | Dudoso: un caudal así parece del Rímac, no del Lurín. Hay que validarlo |
| Chillón y Lurín bajo (varias celdas) | 0–2.5 | < 2 | < 1 | < 1 | **No**: GloFAS no resuelve estos ríos |

- Regla propuesta: si el caudal del Rímac, observado o pronosticado, pasa su percentil 95, se activa la alerta en los distritos ribereños (Lurigancho‑Chosica, Chaclacayo, Ate, El Agustino, SJL, Lima, Rímac, SMP, Carmen de la Legua, Callao). La lista exacta se saca cruzando los distritos con el cauce.

### 3.4 Susceptibilidad estática (qué distritos son inundables)

| Fuente | Estado |
|---|---|
| CENEPRED, *Escenario de riesgo por inundaciones en Lima Metropolitana y el Callao, Fenómeno El Niño 2026* (PDF, 2.9 MB): https://sigrid.cenepred.gob.pe/sigridv3/storage/biblioteca//23279_estudio-de-escenario-de-riesgo-por-inundaciones-en-lima-metropolitana-y-la-provincia-constitucional-del-callao-en-el-marco-del-fenomeno-el-nino-2026-2.pdf | Responde 200. Hay que pasar a mano el nivel de susceptibilidad de cada distrito a una tabla `ubigeo → nivel` |
| CENEPRED SIGRID (visor): https://sigrid.cenepred.gob.pe/sigridv3/mapa?id=0 | Los servicios se movieron a `/arcgis/rest/services/sigrid/...` y piden token. Las URL públicas viejas (`Informacion_CENEPRED`, `Cartografia_Peligros`) responden «not found». **No usarlos desde la app** |
| ANA, *Puntos críticos con peligro de inundación 2025* (PDF, 21 MB): https://sinia.minam.gob.pe/sites/default/files/archivos/public/docs/01%20Informe%20Puntos%20Criticos%202025_0.pdf | Responde 200. Sirve para ubicar los tramos críticos del Rímac, el Chillón y el Lurín (en 2026 la ANA reportó 52 puntos en el Chillón) |

## 4. Enfoque de ML con estos datos

Una fila por **(ubigeo, semana epidemiológica)**.

| Grupo | Variables | Fuente |
|---|---|---|
| Objetivo | casos en t+1, t+2, t+3 y t+4: 4 modelos directos, LightGBM cuantílico Q10/Q50/Q90 | 1.1 + 1.2 |
| Historia | casos con rezago de 1 a 4 semanas, medias móviles de 4, 8 y 12 semanas, tasa por 100 mil, casos de los distritos vecinos (rezago espacial) | 1.1, 1.3, 2.4 |
| Clima | T media, mínima y máxima, HR y punto de rocío con rezagos de 1 a 12 semanas; lluvia de la semana. Para predecir: pronóstico de 16 días y estacional | 2.1 |
| ENSO | anomalía de Niño 1+2 semanal, ONI | 2.2 |
| Estacionalidad | semana del año en seno y coseno | — |
| Distrito (estáticas) | densidad, cobertura de agua (conexiones / población), continuidad del servicio, cortes de agua (`PROB_OPERACIONAL`, hasta 2023) | 1.3, 2.3 |
| Inundación (contexto y alerta) | `emergencia_lluvias_activa`, `semanas_desde_emergencia`, anomalía de caudal del Rímac en distritos ribereños | 3.1, 3.3 |

**Propuesta clave, por confirmar:** entrenar con todos los distritos de la costa (Tumbes, Piura, Lambayeque, La Libertad, Áncash, Lima, Callao e Ica, de 2015 a 2025). Esa franja tuvo brotes grandes en 2017, 2023 y 2024 con un clima parecido al de Lima. Luego se evalúa en Lima. Validación: TimeSeriesSplit con origen móvil; dejar 2024 como temporada de prueba para Lima y usar 2026 (sala situacional) como prueba final fuera de muestra.

**Mapa de calor:** coropleta por distrito con la tasa Q50 de t+1 a t+4 y la banda Q10–Q90. Encima va la alerta de inundación, que sube el semáforo de los distritos con decreto vigente, caudal del Rímac alto o susceptibilidad alta.

## 5. ¿Alcanza con estos datos?

**Para el MVP, sí.** Lo mínimo es casos + población + clima + límites; lo demás suma, pero no bloquea.

| Dato | ¿Lo tenemos? | Si falta |
|---|---|---|
| Casos 2026 por distrito y semana | Solo a mano (sala CDC) | **Bloqueante para la demo «en vivo»**: sin esto el modelo predice desde dic‑2025 |
| Población por distrito | A mano (INEI) | Bloqueante para la tasa por 100 mil |
| Índice aédico / larvario por distrito | **No hay dataset abierto** (las DIRIS lo publican en PDF/boletines) | Sería la variable más fuerte; dejarlo fuera del modelo y nombrarlo como limitación |
| Serotipo circulante (p. ej. ingreso de DENV‑3) | No | Explica parte de 2023‑2024; limitación declarada |
| Movilidad entre distritos | No | Usar casos de distritos vecinos como sustituto |
| Almacenamiento de agua en vivienda | Censo 2017 (manual) | Opcional |
| Fotos etiquetadas de criaderos | No hay dataset público | Ya decidido: probar Gemma 4 zero-shot con 50‑100 fotos propias |

## 6. Proyectos parecidos (referencias, no duplicados)

Nadie en Perú publica hoy un **pronóstico semanal de dengue por distrito**:

- **SENAMHI:** emite avisos de calor y lluvia y hace un monitoreo conjunto con el CDC, pero no pronostica dengue. No se duplica; sus avisos pueden ser una entrada de la alerta.
- **CDC-MINSA:** la sala situacional es descriptiva (lo que ya pasó) y las alertas epidemiológicas listan regiones, sin pronóstico.
- **CENEPRED:** escenarios de riesgo por lluvias, inundaciones y El Niño, sin dengue. Su método (anomalías de lluvia de 1983, 1998, 2017 y 2023) sirve de referencia para la capa de inundaciones.

Referencias útiles para copiar el *cómo*:

| Proyecto | Qué tomar | Diferencia con VectorIQ |
|---|---|---|
| Mills y Donnelly 2024, PLOS NTD ([artículo](https://journals.plos.org/plosntds/article?id=10.1371/journal.pntd.0012596), [código R](https://github.com/cathalmills/peru_dengue)) | Piura, Tumbes y Lambayeque, mensual, 1 mes adelante. Modelo bayesiano INLA con rezagos distribuidos; usa Tmax, Tmin, lluvia, SPI‑6 e **ICEN** (mejor que ONI). Detectó el 100 % de los brotes 2018‑2021 con pocas falsas alarmas | Por departamento y mes; nosotros, por distrito, semanal y con Lima |
| [Mosqlimate / InfoDengue](https://mosqlimate-client.readthedocs.io/en/latest/tutorials/API/datastore/) (Brasil) | El referente más cercano: alertas semanales por municipio con niveles de color, datos de clima + casos y competencias abiertas de modelos | Brasil; buena guía para el semáforo y la validación |
| [Ensemble LSTM + CatBoost](https://www.climatechange.ai/papers/icml2021/10) (ICML 2021) | Perú por departamento, 1 mes adelante; temperatura y viento fueron las variables clave. Falló en picos súbitos | Confirma que hace falta incluir los casos recientes como variable |
| [Ensemble reproducible Brasil → Perú](https://www.nature.com/articles/s41598-024-52796-9) (Sci. Rep. 2024) | Entrenar en un lugar con muchos datos y aplicar a otro | Apoya la idea de entrenar con toda la costa |
| [Riesgo por ecorregión en Perú](https://www.sciencedirect.com/science/article/pii/S2666017226001288) (2026) | En la costa el clima solo predice mal; pesan factores no climáticos como la movilidad | Advierte no prometer demasiado con clima solo |

## 7. Pendientes que necesitan una persona

1. **Bajar el CSV de dengue** (112 MB) desde el navegador o con un User-Agent de navegador.
2. **Exportar el 2026 semanal** de la sala situacional del CDC, por distrito de Lima y Callao, para tener una prueba real y la última semana con datos.
3. **Bajar la población distrital del INEI 2018–2026** (gob.pe bloquea las descargas automáticas).
4. **Pasar a una tabla la susceptibilidad por distrito** del PDF de CENEPRED 2026.
5. Decidir si se entrena con toda la costa (recomendado) o solo con Lima.
