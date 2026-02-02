# Stage 1: The runtime
FROM nginx:alpine
# Copy your static files to the Nginx html directory
COPY ./src /usr/share/nginx/html
# Expose port 80
EXPOSE 80
CMD ["nginx", "-g", "daemon off;"]