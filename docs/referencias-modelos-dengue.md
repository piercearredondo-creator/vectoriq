# VectorIQ: qué aprendimos de los proyectos de referencia

Revisado el 2026-12-12. Leí el código de Mills y Donnelly directamente del repositorio. Lo demás sale de las páginas y PDFs públicos; donde no pude leer el texto completo, lo indico.
Complementa a [datos-ml-mapa-calor-inundaciones.md](datos-ml-mapa-calor-inundaciones.md).

## Resumen: qué adoptamos

1. **Variable de "impulso" del brote** (de Mills): un índice RSI de la incidencia de las últimas semanas, con rezago. Es lo que permite anticipar los picos, que es donde fallan los modelos que solo usan clima.
2. **ICEN o Niño 1+2 en vez de ONI** (de Mills): el índice costero explica mejor el dengue de la costa peruana.
3. **Rezagos de clima de 1 a 4 meses** (Mills), que en semanas son de 4 a 16, con una curva suave en vez de un rezago por columna.
4. **Salida como probabilidad de superar umbrales** (Mills): P(incidencia ≥ umbral). Eso alimenta directamente el semáforo.
5. **Semáforo de 4 niveles al estilo InfoDengue:** verde, amarillo (clima favorable con casos), naranja (crece varias semanas seguidas) y rojo (por encima del umbral epidémico).
6. **Evaluación con intervalos:** CRPS y log score (Mosqlimate), más tasa de detección de brotes y de falsas alarmas (Mills). No MAPE.
7. **Expectativas honestas:** todos los modelos fallan en los picos súbitos, y en la costa el clima por sí solo predice mal. La historia de casos tiene que ser una variable.

## 1. Mills y Donnelly 2024: el referente peruano

[Artículo en PLOS NTD](https://journals.plos.org/plosntds/article?id=10.1371/journal.pntd.0012596) · [código R](https://github.com/cathalmills/peru_dengue) (6 scripts, sin licencia: **solo como guía, no copiar código**)

| Aspecto | Qué hicieron (verificado en el código) | Cómo lo adaptamos |
|---|---|---|
| Ámbito | Piura, Tumbes y Lambayeque, por departamento y mes, de 2010 a 2021 | Distrito y semana, costa completa con evaluación en Lima |
| Objetivo | `CASES` con la población como *offset*; `DIR = casos / POP_INTERPOLADA × 100 000` | Igual: población interpolada mes a mes entre los valores anuales del INEI |
| Modelo | INLA binomial negativa: `f(MONTH, replicate=región)` + `f(región, bym2)` + `f(YEAR, iid)` + `SEASON` + `RSI_lag` + bases de clima | LightGBM cuantílico (más simple de llevar a producción). INLA queda como modelo de comparación si sobra tiempo |
| Clima | Tmax, Tmin y lluvia (WorldClim 2.1), SPI‑6 e ICEN (`E_INDEX`); rezagos `k = 1:4` meses, `crossbasis` con spline `bs` y nudo en 2 | Tmax, Tmin, HR, punto de rocío y lluvia (Open-Meteo); Niño 1+2 o ICEN; rezagos de 1 a 16 semanas resumidos en medias móviles de 4, 8 y 12 semanas |
| Impulso | `RSI(DIR, n = 3)` por región (TTR), usado con rezago de 1 (`RSI_DIR_POP_INTERP_LAG`) | `rsi_4s`: RSI de la tasa con ventana de 4 semanas, rezago 1 |
| Estacionalidad | `SEASON` binaria (meses de verano) + efecto aleatorio de mes | semana del año en seno y coseno + indicador de verano (dic‑abr) |
| Pronóstico | Ventana creciente: entrena hasta t y predice t+1, con muestras de la posterior | Origen móvil semanal y 4 modelos directos (t+1 a t+4) |
| Umbrales | P(DIR ≥ 50) y P(DIR ≥ 150) por 100 mil al mes, y P(DIR ≥ percentil 95 histórico de la región) | Umbral semanal equivalente (≈ 12 y ≈ 35 por 100 mil por semana), calibrado con la distribución costera |
| Métricas | MAE de la mediana, cobertura del IC 95 %, I de Moran de los residuos, detección de brotes (93‑100 %) con falsas alarmas de 0.05‑0.12 | Igual, más CRPS |

**Lecciones:** el ICEN ganó al ONI. El RSI es lo que más ayuda a anticipar los picos. Su límite es que trabaja por departamento y mes, con solo un mes de horizonte.

## 2. InfoDengue y Mosqlimate (Brasil): el referente operativo

[InfoDengue](https://info.dengue.mat.br/informacoes/) · [cliente Mosqlimate](https://mosqlimate-client.readthedocs.io/en/latest/tutorials/API/datastore/) · [artículo de la plataforma](https://arxiv.org/html/2410.18945v1) · [código AlertaDengue](https://github.com/AlertaDengue/AlertaDengue) (GPL‑3.0)

**Datos:** todos los casos notificados (no solo los confirmados), clima ERA5‑Land por municipio y población anual. Corrigen el retraso de notificación con un *nowcasting* bayesiano: publican `casos_est`, `casos_est_min` y `casos_est_max`.

**Semáforo semanal por municipio:**

| Nivel | Regla |
|---|---|
| 🟢 Verde | Clima desfavorable y poca actividad |
| 🟡 Amarillo | Clima favorable (temperatura o humedad sobre el umbral local) **y** al menos 1 caso |
| 🟠 Naranja | Incidencia que sube, con **Rt > 1 al menos 2 semanas seguidas** |
| 🔴 Rojo | Incidencia por encima del **90 % del umbral epidémico** (método MEM) |

- Los umbrales de clima se sacan de árboles de decisión que relacionan el clima con Rt > 1 en cada ciudad. Ejemplos publicados: en Río, temperatura > 22 °C; en Fortaleza, humedad máxima > 85 %.
- El Rt usa un intervalo generacional que depende de la temperatura.
- El MEM (Vega et al. 2012) fija umbrales pre‑epidémico y epidémico a partir de las temporadas pasadas. **En Lima no sirve**: hay muy pocas temporadas. Igual que el canal endémico.

**Mosqlimate:** API con casos y clima de Brasil (requiere clave), registro de modelos y competencias de pronóstico. Cada predicción entrega `date, pred, lower, upper` (IC 95 %). Ranking por **CRPS** y **log score**, suponiendo una normal con σ = (upper − lower) / 4, más MAE y MSE.

**Cómo lo adaptamos para Lima:**

- 🟡 Amarillo: punto de rocío o T mínima sobre el umbral aprendido con la costa (árbol de decisión simple), más al menos 1 caso en las últimas 2 semanas.
- 🟠 Naranja: en vez de estimar Rt, usar el **pronóstico**: Q50 de t+1 mayor que la semana actual durante 2 semanas, o RSI > 70.
- 🔴 Rojo: P(tasa t+1 ≥ umbral epidémico) ≥ 0.5, con el umbral fijo de la sección 1.
- Retraso de notificación: las 2 últimas semanas siempre llegan incompletas. Lo mínimo es marcarlas como "provisionales" en el mapa. El *nowcasting* queda fuera del MVP.

## 3. Modelos de machine learning

| Estudio | Lo útil | Lo que no sirve |
|---|---|---|
| [Ensemble LSTM + CatBoost, ICML 2021](https://www.climatechange.ai/papers/icml2021/10) (Perú por departamento, mensual 2010‑2019, 1 mes adelante) | Temperatura del aire y viento fueron las variables más importantes | Falló en picos súbitos. Solo leí el resumen: el PDF no se pudo extraer |
| [Ensemble reproducible, Sci Rep 2024](https://pmc.ncbi.nlm.nih.gov/articles/PMC10869339/) ([código](https://github.com/ESA-PhiLab/ESA-UNICEF_DengueForecastProject), Apache‑2.0) | Entrenado en Brasil y probado en Perú. Usa incidencia por 100 mil. CatBoost (lr 0.001, hasta 27 000 iteraciones, *early stopping* 300) + LSTM + SVR, combinados con un Random Forest. Error normalizado en Piura de 0.117 | Mensual y por departamento; no maneja los ceros ("no logra buen desempeño cerca de cero") |
| [Random Forest en Iquitos, 2024](https://arxiv.org/html/2404.05266) ([código](https://github.com/ecgabrick/ClimateDengueForecast)) | Semanal, 1 semana adelante. Importancias: casos 0.39; HR, humedad absoluta y lluvia 0.13 cada una; T mínima 0.11. Con clima, MAE 4.42 y r 0.83. Partición cronológica con 56 % de entrenamiento | Solo 1 semana de rezago; también falla en los picos más altos |
| [Riesgo por ecorregión en Perú, 2026](https://www.sciencedirect.com/science/article/pii/S2666017226001288) | Muy bueno en la Amazonía (R² 0.78); **malo en la costa**, donde pesan factores no climáticos | No se pudo leer completo (acceso bloqueado) |

**Conclusiones para VectorIQ:**

- Los casos recientes son la variable más fuerte en todos los estudios. El clima suma, pero no alcanza solo.
- Con muchos ceros (~86 % en Lima), conviene una función de pérdida Poisson o Tweedie, o un modelo de dos partes (¿habrá casos? / ¿cuántos?). La regresión directa sobre la tasa falla cerca de cero.
- Nadie predice bien los picos súbitos. Por eso hay que mostrar el intervalo Q10–Q90 y la probabilidad de superar el umbral, no solo un número.

## 4. Receta final para el modelo

```
Unidad:       ubigeo × semana epidemiológica (MVP: solo los 43 distritos de Lima; después: costa Tumbes…Ica)
Objetivo:     casos en t+h (h = 1..4), con log(población) como offset o tasa por 100 mil
Modelo:       LightGBM con objetivo Tweedie (punto) + cuantílico Q10/Q50/Q90 (intervalo)
Variables:
  historia    casos lag 1-4, media móvil 4/8/12, rsi_4s lag 1, casos de vecinos lag 1-2
  clima       Tmin, Tmax, HR, punto de rocío, lluvia: medias móviles 4/8/12 con lag 1
  ENSO        Niño 1+2 (anomalía semanal) lag 4/8/12; ICEN si se consigue
  calendario  sin/cos de la semana del año, indicador de verano
  distrito    densidad, cobertura de agua, cortes de agua (hasta 2023), decreto de emergencia activo
Validación:   origen móvil semanal; prueba 2024 (Lima) y 2026 (sala situacional CDC)
Métricas:     MAE, CRPS, cobertura Q10–Q90, detección de brotes y tasa de falsas alarmas
              (umbral ≈ 12 por 100 mil por semana)
Semáforo:     verde / amarillo (clima + caso) / naranja (subida 2 semanas o RSI > 70) /
              rojo (P(≥ umbral) ≥ 0.5); +1 nivel si hay alerta de inundación
```

## 5. Licencias

- **Mills y Donnelly:** repositorio sin licencia. Se puede leer y citar, pero no copiar su código.
- **ESA‑UNICEF:** Apache‑2.0, reutilizable citando la fuente.
- **AlertaDengue:** GPL‑3.0; si se copia código, el proyecto también tendría que ser GPL. Mejor reimplementar las reglas, que son simples.
- **Iquitos (ecgabrick):** sin licencia declarada.
