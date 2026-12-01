plugins {
    java
    jacoco
}

group = "dev.cadencopper"

java {
    toolchain { languageVersion.set(JavaLanguageVersion.of(21)) }
}

repositories {
    mavenCentral()
    maven("https://repo.papermc.io/repository/maven-public/")
}

dependencies {
    compileOnly("io.papermc.paper:paper-api:1.21.8-R0.1-SNAPSHOT")
    testImplementation("io.papermc.paper:paper-api:1.21.8-R0.1-SNAPSHOT")
    testImplementation(platform("org.junit:junit-bom:6.1.3"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

// The Go helpers ship inside the jar, one per CPU; Exec inputs/outputs keep them up-to-date-checked.
fun helperTask(arch: String) = tasks.register<Exec>("buildHelper-$arch") {
    workingDir = file("../helper")
    inputs.files(fileTree("../helper") { include("*.go", "go.mod", "go.sum"); exclude("*_test.go") })
    outputs.file("../helper/dist/tailcraft-helper-linux-$arch")
    environment("CGO_ENABLED", "0")
    environment("GOOS", "linux")
    environment("GOARCH", arch)
    commandLine("go", "build", "-trimpath", "-ldflags", "-s -w", "-o", "dist/tailcraft-helper-linux-$arch", ".")
}
val helperAmd64 = helperTask("amd64")
val helperArm64 = helperTask("arm64")

// The notices come from the amd64 binary, so both must link exactly the same modules.
val buildHelper = tasks.register<Exec>("buildHelper") {
    dependsOn(helperAmd64, helperArm64)
    workingDir = file("../helper")
    inputs.files(helperAmd64, helperArm64, "../helper/notices.sh")
    outputs.file("../helper/dist/THIRD_PARTY_NOTICES.txt")
    commandLine("bash", "-c",
        "mods() { go version -m \"\$1\" | awk '\$1==\"dep\"{print \$2, \$3}'; } && " +
        "diff <(mods dist/tailcraft-helper-linux-amd64) <(mods dist/tailcraft-helper-linux-arm64) >&2 || " +
        "{ echo 'amd64 and arm64 helpers link different modules' >&2; exit 1; }; " +
        "./notices.sh dist/tailcraft-helper-linux-amd64 dist/THIRD_PARTY_NOTICES.txt")
}

tasks.processResources {
    filesMatching("plugin.yml") { expand("version" to project.version) }
    from(helperAmd64) { into("helper") }
    from(helperArm64) { into("helper") }
    from(buildHelper) { into("META-INF") }
    from("../LICENSE") { into("META-INF") }
}

tasks.jar { archiveBaseName.set("TailCraft") }
tasks.test {
    useJUnitPlatform()
    finalizedBy(tasks.jacocoTestReport)
}
tasks.jacocoTestReport {
    reports { xml.required.set(true); csv.required.set(true) }
}
// A floor just under today's coverage, so it can't quietly drop; raise it when tests are added.
tasks.jacocoTestCoverageVerification {
    violationRules { rule { limit { counter = "LINE"; minimum = "0.34".toBigDecimal() } } }
}
tasks.check { dependsOn(tasks.jacocoTestCoverageVerification) }
