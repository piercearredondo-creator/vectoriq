# Vigía Dengue (nota del 9 dic) frente a VectorIQ (arquitectura actual)

12 dic 2026. Compara la nota inicial del grupo con lo decidido en estos días y con lo que dice la investigación sobre "predecir focos".

## 1. Las dos ideas, lado a lado

| | Nota Vigía Dengue (9 dic) | VectorIQ hoy |
|---|---|---|
| Usuario principal | **Brigadista** en una casa | Ciudadano con su celular |
| Foto | Recipiente con agua → tipo, agua visible, riesgo, motivo, confianza (JSON) | Lugar → peligros y soluciones (MINSA/OPS) |
| Dónde corre la IA | Gemma 4 E2B/E4B **en el dispositivo** (sin señal) + Gemini | Gemini Flash en la nube, Gemma 4 nube de respaldo |
| Pronóstico | Índice de riesgo por distrito (diseño, no modelo) | Modelo scikit-learn por distrito, 1–4 semanas |
| Pantalla nueva clave | Captura y clasificación + **ruta del día** | Captura + semáforo del distrito |
| Panel | Las 5 pantallas de Stitch como vista del **supervisor** | Panel web Flutter con mapa por distrito |
| Stack | Stitch → AI Studio Build (React/Node) → Cloud Run | Flutter + Firebase + Cloud Functions + Cloud Run Job |
| Tracks | Impacto Social + **IA Local/Edge** | Impacto Social + Multimodal |

Coinciden en lo esencial: foto → criadero potencial, nada de diagnóstico de personas, datos del CDC por distrito, Firebase con modo sin señal.

## 2. ¿Se pueden "predecir focos"? Lo que dice la investigación

**A escala de casa o manzana, no con datos abiertos de Perú.**

- Los casos del CDC solo traen distrito (ubigeo); no hay dirección ni coordenadas.
- No encontré índice aédico ni ovitrampas por sector en datos abiertos; está en las DIRIS (Salud Ambiental), no publicado.
- Los estudios que predicen a escala fina usan datos que aquí no hay:
  - Haddawy et al. 2019 (Tailandia): detectan 8 tipos de recipientes en Google Street View (F1 0,91) y la densidad de recipientes predice el índice de Breteau (R² 0,67). Pero el seguimiento muestra que predice la incidencia de dengue solo de forma débil a moderada.
  - Camino Verde (México y Nicaragua): los índices larvarios **no** se asociaron con infección reciente a nivel de hogar y fueron débiles a nivel de conglomerado.
  - Modelos por manzana (p. ej. Random Forest con vigilancia entomológica histórica) necesitan años de inspecciones georreferenciadas.

**Lo que sí se puede hacer:**

1. **Pronosticar por distrito** (1–4 semanas): es el estándar (InfoDengue en Brasil por municipio, Mills y Donnelly en Perú por distrito).
2. **Detectar criaderos potenciales en una foto**: el benchmark VisText-Mosquito (2025) prueba modelos de visión y lenguaje sin entrenamiento; Gemini 2.5 Flash fue de los mejores en modo zero-shot. Errores típicos: confundir una llanta seca con criadero y fallar con objetos tapados. Por eso la salida debe decir "criadero potencial" con confianza, y pedir confirmar "¿tiene agua?".
3. **Que los focos salgan de los propios hallazgos**: cada foto con GPS que el modelo marca como criadero se acumula. Agrupados por cuadrante (p. ej. 500 m), forman el mapa de **focos observados**. No es una predicción: es vigilancia, y con el tiempo es el dato que hoy no existe para entrenar un modelo fino.

**Conclusión:** "predicción de focos infecciosos" se presenta como **riesgo por distrito (predicho) + criaderos encontrados por cuadrante (observados)**. Los cuadrantes que preguntaste antes encajan aquí, no en el modelo.

## 3. Dato que corrige nuestro resumen

La nota dice que el CSV tiene 14,7 % de filas duplicadas. Lo verifiqué:

- 148 787 filas idénticas en todas las columnas (14,0 % del total).
- En Lima Metropolitana: 23 310 de 107 710 (**21,6 %**).
- Ojo: el CSV no trae ID de caso. Dos personas del mismo distrito, semana, edad y sexo dan filas idénticas, sobre todo en la epidemia de 2024. **No borrarlas a ciegas**: comparar el total por año con la sala situacional del CDC y decidir.
- La nota dice que 2025 corta cerca de la SE 30; el CSV tiene semanas hasta la SE 53 en 2025 (con muy pocos casos). Revisar si las últimas semanas están completas.

## 4. Decisión: el usuario principal es el ciudadano

Decidido el 12 dic: se toma la foto y el JSON de la nota, pero el centro del demo es el **ciudadano**, no el brigadista.

1. **Flujo del ciudadano:** abre la app → ve el semáforo de su distrito → fotografía un recipiente o lugar → Gemini responde "criadero potencial" con tipo, agua visible, riesgo, motivo y confianza, más qué hacer según MINSA/OPS (tapar, voltear, cepillar, botar) → el reporte se guarda con GPS.
2. **Salida de Gemini:** el JSON de la nota (tipo de recipiente, agua visible, riesgo, motivo, confianza) + las acciones para el ciudadano. Si la confianza es baja o no se ve agua, la app pregunta "¿tiene agua?" antes de guardar.
3. **Panel = las 5 pantallas de Stitch para la DIRIS o el centro de salud:** riesgo por distrito + **criaderos reportados por cuadrante** (solo cuadros con 3 reportes o más, sin pines individuales). "Estado de la carga" pasa a mostrar también los reportes recibidos por semana.
4. **Lo que sale del alcance:** la "ruta del día" y el "no pude entrar" (son del brigadista). Quedan como idea futura: el panel podría sugerir a dónde mandar brigadas según los cuadrantes con más reportes.
5. **Sin señal:** el reporte queda en cola (como ya está). Gemma sin red, solo en laptop y solo si sobra tiempo.
6. **Stack y arquitectura de GCP:** no cambian.
7. **Pitch:** tracks IA para Impacto Social + IA Multimodal. El valor: el ciudadano aprende a eliminar el criadero en el momento, y la DIRIS ve dónde se concentran los criaderos y qué distritos suben de riesgo.

## 5. Para hoy (el evento es hoy, 12 dic, 09:00–18:00)

Si hay que recortar, el orden es:

1. Captura → Gemini → JSON + acciones → guardar con GPS (el demo de 3 minutos sale de aquí).
2. Cola sin señal (modo avión en el demo).
3. Panel: mapa por distrito con riesgo + criaderos agregados por cuadrante.
4. Pronóstico real del modelo (si no llega, el panel usa el índice simple por distrito de la nota).
5. Gemma en laptop sin red.

## Fuentes

- Haddawy et al. 2019, PLOS NTD: https://pmc.ncbi.nlm.nih.gov/articles/PMC6687207/
- Seguimiento con incidencia (Bremen): https://media.suub.uni-bremen.de/handle/elib/3509?locale=en
- Camino Verde, índices entomológicos: https://www.ncbi.nlm.nih.gov/pmc/articles/PMC7588090/
- VisText-Mosquito (benchmark con Gemini 2.5 Flash): https://arxiv.org/abs/2506.14629
- Mapeo con satélite y Street View: https://pmc.ncbi.nlm.nih.gov/articles/PMC11303731/
- Detección con dron (Passos et al.): https://arxiv.org/pdf/2007.14863
- Revisión ML dengue en Latinoamérica: https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9611387/
