pipeline {
    agent { label 'docker' }
    options {
        disableConcurrentBuilds()
        timestamps()
        timeout(time: 20, unit: 'MINUTES')
    }
    parameters {
        choice(name: 'ACTION', choices: ['cycle', 'deploy', 'verify', 'stop'], description: 'Run a disposable deploy and smoke test, or manage the persistent demo.')
    }
    environment {
        DEMO_DB_PASSWORD = credentials('three-tier-demo-db-password')
        SMOKE_FROM_CONTAINER = '1'
    }
    stages {
        stage('Select Compose project') {
            steps {
                script {
                    env.LAB_DIR = fileExists('compose.yaml') ? '.' : 'Semester-08/Cloud-Computing/Projects/AWS-VPC-EC2-Terraform-Project/three-tier'
                    env.COMPOSE_PROJECT_NAME = 'jenkins-three-tier'
                    env.DEMO_PORT = '18089'
                    if (params.ACTION == 'cycle') {
                        env.COMPOSE_PROJECT_NAME = sh(script: 'printf "jenkins-three-tier-%s" "$(cat /proc/sys/kernel/random/uuid)"', returnStdout: true).trim()
                        env.DEMO_PORT = '0'
                    }
                }
            }
        }
        stage('Deploy') {
            when { expression { params.ACTION in ['cycle', 'deploy'] } }
            steps {
                dir(env.LAB_DIR) {
                    sh 'ansible-playbook -i localhost, ansible/deploy.yml --skip-tags smoke'
                }
            }
        }
        stage('Smoke test') {
            when { expression { params.ACTION != 'stop' } }
            steps {
                dir(env.LAB_DIR) {
                    sh 'bash scripts/smoke.sh'
                }
            }
        }
        stage('Stop persistent demo') {
            when { expression { params.ACTION == 'stop' } }
            steps {
                dir(env.LAB_DIR) {
                    sh 'ansible-playbook -i localhost, ansible/deploy.yml -e deployment_state=down'
                }
            }
        }
    }
    post {
        always {
            script {
                if (params.ACTION == 'cycle' && env.COMPOSE_PROJECT_NAME?.startsWith('jenkins-three-tier-')) {
                    dir(env.LAB_DIR) {
                        sh label: 'Remove disposable containers, networks and database volume', script: '''
                            set -eu
                            docker compose down --volumes --remove-orphans --rmi local
                            label="label=com.docker.compose.project=$COMPOSE_PROJECT_NAME"
                            test -z "$(docker ps -aq --filter "$label")"
                            test -z "$(docker network ls -q --filter "$label")"
                            test -z "$(docker volume ls -q --filter "$label")"
                            echo "Cleanup verified for $COMPOSE_PROJECT_NAME"
                        '''
                    }
                }
            }
        }
    }
}
